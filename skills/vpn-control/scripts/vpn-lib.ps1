# Shared UIA helpers for the AmneziaVPN control scripts (dot-source from vpn.ps1 / vpn-server.ps1).
#
# Why matching is by id SUFFIX + Name and not by exact AutomationId: the app's ids carry
# version-specific QML type numbers (e.g. ConnectButton_QMLTYPE_118, CountryListItem_QMLTYPE_165)
# that change between builds. Observed structure (app v5.x, Dec 2026 build):
#   - connect button: id *ConnectButton*, name 'Connect' / 'Connected'
#   - server button:  id *HomeInfoButton*, name = current country (e.g. 'Netherlands')
#   - protocol button: id *HomeInfoButton*, name = 'VLESS' / 'WireGuard' / ...
#   - split-tunnel btn: id *HomeInfoButton_QMLTYPE_130_QML_148, name 'Split tunneling enabled'
#   - picker countries: ListItem, id *CountryListItem*, name = country
#   - tabs: TabItem, name 'Home' / 'Settings' / 'Add'
# A MINIMIZED main window hides its content from UIA (buttons not findable) — restore it first.

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class AmzWin32 {
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
}
"@

function Find-AmneziaWindow {
  # Returns the AmneziaVPN top-level window element, or $null. If the app process exists but
  # no window is in the UIA tree (minimized / closed to tray), restore it via Win32 and retry.
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, "AmneziaVPN")
  $win = $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $cond)
  if ($win) { return $win }
  $proc = Get-Process -Name AmneziaVPN -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($proc -and $proc.MainWindowHandle -ne 0) {
    [AmzWin32]::ShowWindow([IntPtr]$proc.MainWindowHandle, 9) | Out-Null   # SW_RESTORE
    Start-Sleep -Seconds 2
    $win = $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $cond)
  }
  return $win
}

function Restore-AmneziaWindow($win) {
  # Restore a minimized window (UIA can see the window element but not its children while iconic).
  try {
    $h = [IntPtr]$win.Current.NativeWindowHandle
    if ($h -eq [IntPtr]::Zero) { return $false }
    if ([AmzWin32]::IsIconic($h)) { [AmzWin32]::ShowWindow($h, 9) | Out-Null }
    Start-Sleep -Milliseconds 800
    return $true
  } catch { return $false }
}

function Find-AmneziaEl($win, [scriptblock]$filter) {
  foreach ($e in $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    try { if (& $filter $e) { return $e } } catch {}
  }
  return $null
}

function Get-ConnectBtn($win) {
  return Find-AmneziaEl $win {
    param($e)
    $e.Current.AutomationId -like '*ConnectButton*' -and $e.Current.Name -match '^(Connect|Connected)$'
  }
}

function Get-ServerBtn($win) {
  # The country button in the connect bar (excludes protocol / split-tunnel siblings).
  return Find-AmneziaEl $win {
    param($e)
    $e.Current.AutomationId -like '*HomeInfoButton*' -and
    $e.Current.Name -ne '' -and
    $e.Current.Name -notmatch '^(VLESS|WireGuard|OpenVPN|IKEv2)$' -and
    $e.Current.Name -notlike 'Split tunneling*'
  }
}

function Get-CountryItem($win, [string]$name) {
  return Find-AmneziaEl $win {
    param($e)
    $e.Current.AutomationId -like '*CountryListItem*' -and $e.Current.Name -eq $name
  }
}

function Invoke-AmzEl($el) {
  $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
}

function Dump-AmzTree($win, [int]$max = 80) {
  $all = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $i = 0
  foreach ($e in $all) {
    if ($i -ge $max) { Write-Output "  ...truncated"; break }
    Write-Output ("  [" + $e.Current.ControlType.ProgrammaticName + "] name='" + $e.Current.Name + "' id='" + $e.Current.AutomationId + "' cls='" + $e.Current.ClassName + "'")
    $i++
  }
}

function Wait-AmzState($win, [scriptblock]$cond, [int]$timeoutSec = 90) {
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 2
    if (& $cond) { return $true }
  }
  return $false
}