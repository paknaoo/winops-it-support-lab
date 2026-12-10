# Start-DC01Backup.ps1 - version 2026-12-10.2
# Runs as SYSTEM (DC01$ on the network). No credentials in this file.
# Daily: GPO backup + DHCP export, copied to BK01. System state when the last success is older than N days (D-084).
param(
  [switch]$IncludeSystemState,
  [int]$SystemStateMaxAgeDays = 7,
  [int]$Keep = 7
)
$ErrorActionPreference = 'Stop'
$stamp     = Get-Date -Format 'yyyy-MM-dd_HHmm'
$log       = "C:\Scripts\Logs\DC01Backup_$stamp.log"
$target    = '\\BK01\DCBackup$'
$stateFile = 'C:\Backup\systemstate_last_success.txt'
$fmt       = 'yyyy-MM-dd HH:mm:ss'
$inv       = [Globalization.CultureInfo]::InvariantCulture
$errors    = 0
function Write-Log([string]$m) { Add-Content -Path $log -Value ('{0} {1}' -f (Get-Date -Format $fmt), $m) }

Write-Log "Start. IncludeSystemState=$IncludeSystemState"

# 1. GPO backup (local)
$gpoDir = "C:\Backup\GPO\$stamp"
try {
  New-Item -ItemType Directory -Path $gpoDir -Force | Out-Null
  $n = (Backup-GPO -All -Path $gpoDir | Measure-Object).Count
  Write-Log "GPO backup OK: $n GPOs -> $gpoDir"
} catch { $errors++; Write-Log "ERROR GPO backup: $($_.Exception.Message)" }

# 2. DHCP export (local)
$dhcpFile = "C:\Backup\DHCP\dhcp_export_$stamp.xml"
try {
  Export-DhcpServer -File $dhcpFile -Leases -Force
  Write-Log "DHCP export OK: $dhcpFile ($((Get-Item $dhcpFile).Length) B)"
} catch { $errors++; Write-Log "ERROR DHCP export: $($_.Exception.Message)" }

# 3. Copy to BK01
$dst = "$target\Config\$stamp"
try {
  New-Item -ItemType Directory -Path $dst -Force | Out-Null
  Copy-Item -Path $gpoDir -Destination "$dst\GPO" -Recurse -Force
  Copy-Item -Path $dhcpFile -Destination $dst -Force
  Write-Log "Copy to BK01 OK: $dst"
} catch { $errors++; Write-Log "ERROR copy to BK01: $($_.Exception.Message)" }

# 4. Retention: keep the newest $Keep versions
try {
  Get-ChildItem 'C:\Backup\GPO' -Directory | Sort-Object Name -Descending | Select-Object -Skip $Keep | Remove-Item -Recurse -Force
  Get-ChildItem 'C:\Backup\DHCP' -File -Filter 'dhcp_export_*.xml' | Sort-Object Name -Descending | Select-Object -Skip $Keep | Remove-Item -Force
  Get-ChildItem "$target\Config" -Directory | Sort-Object Name -Descending | Select-Object -Skip $Keep | Remove-Item -Recurse -Force
  Write-Log "Retention OK: keep $Keep"
} catch { $errors++; Write-Log "ERROR retention: $($_.Exception.Message)" }

# 5. System state when due
$due = [bool]$IncludeSystemState
if (-not $due) {
  if (Test-Path $stateFile) {
    $last = [datetime]::ParseExact((Get-Content $stateFile -TotalCount 1).Trim(), $fmt, $inv)
    $due  = ((Get-Date) - $last).TotalDays -ge $SystemStateMaxAgeDays
    Write-Log "Last system state: $($last.ToString($fmt)), due: $due"
  } else { $due = $true; Write-Log 'No system state record, due: True' }
}
if ($due) {
  Write-Log 'System state backup start'
  $ErrorActionPreference = 'Continue'
  $out = & "$env:SystemRoot\System32\wbadmin.exe" start systemstatebackup "-backupTarget:$target" -quiet 2>&1
  $rc  = $LASTEXITCODE
  $ErrorActionPreference = 'Stop'
  $out | ForEach-Object { "$_" -split "`r" } |
    Where-Object { $_.Trim() -and $_ -notmatch '^\s*(Overall progress: \d+%\.|Currently backing up files reported by .+\.\.\.|Found \(\d+\) files\.)\s*$' } |
    ForEach-Object { Write-Log "  wbadmin: $($_.Trim())" }
  if ($rc -eq 0) { Set-Content -Path $stateFile -Value (Get-Date -Format $fmt); Write-Log 'System state backup OK' }
  else { $errors++; Write-Log "ERROR system state backup: wbadmin exit $rc" }
}

Write-Log "End. Errors: $errors"
exit $errors
