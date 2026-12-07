<#
.SYNOPSIS
    Phase 16: BK01 backup target and FS01 backup configuration
    (VSS, Windows Server Backup, status marker).

.DESCRIPTION
    Run from WKS-001 as a domain administrator, in an elevated window.
    Idempotent: [=] already as required, [+] created or corrected, [!] needs attention.

    No secrets in this script. The svc-backup password is asked for only when:
      - the account does not exist (entered twice and compared, LL-073), or
      - the Windows Server Backup policy on FS01 has to be (re)written.

    Decisions: D-076 (least-privilege shares, EncryptData), D-077 (status marker as FS01$),
    D-078 (VSS layer 1), D-079 (WSB layer 2), D-080 (svc-backup in local Backup Operators on FS01).
    Lessons: LL-047 (pick disk by state and size), LL-073 (password twice),
    LL-090 (CREATOR OWNER entry needs /remove:g).

.NOTES
    Version: 2026-12-07.1
#>
#Requires -Modules ActiveDirectory
[CmdletBinding()]
param(
    [string]$BackupServer = 'BK01',
    [string]$FileServer   = 'FS01',
    [int]   $BackupDiskGB = 80,
    [string]$BackupTime   = '21:00'
)

$ErrorActionPreference = 'Stop'

$domain     = Get-ADDomain
$netbios    = $domain.NetBIOSName
$svc        = 'svc-backup'
$svcAccount = "$netbios\$svc"
$fsAccount  = "$netbios\$FileServer`$"
$target     = "\\$BackupServer\Backup$"
$markerPath = "\\$BackupServer\Status$\$($FileServer)_backup_status.json"
$svcDesc    = "Windows Server Backup on $($FileServer): local Backup Operators on $($FileServer), write to $target (phase 16, D-080)"

$script:svcCred = $null
function Get-SvcCredential {
    if (-not $script:svcCred) {
        $pw = Read-Host -AsSecureString "Password for $svcAccount"
        $script:svcCred = [pscredential]::new($svcAccount, $pw)
    }
    $script:svcCred
}

# ACL helpers, also sent to the servers as text.
function Test-CleanAcl {
    param([string]$Path, [hashtable]$Want)
    # $Want: identity -> 'F' or 'M'. Clean = protected, explicit only, exactly these entries, (OI)(CI).
    $map  = @{ F = 'FullControl'; M = 'Modify, Synchronize' }
    $acl  = Get-Acl -LiteralPath $Path
    if (-not $acl.AreAccessRulesProtected) { return $false }
    $rules = @($acl.Access)
    if ($rules.Count -ne $Want.Count) { return $false }
    foreach ($r in $rules) {
        $id = $r.IdentityReference.Value
        if (-not $Want.ContainsKey($id))                                   { return $false }
        if ($r.IsInherited -or "$($r.AccessControlType)" -ne 'Allow')      { return $false }
        if ("$($r.FileSystemRights)" -ne $map[$Want[$id]])                 { return $false }
        if ("$($r.InheritanceFlags)" -ne 'ContainerInherit, ObjectInherit') { return $false }
    }
    return $true
}
function Set-CleanAcl {
    param([string]$Path, [hashtable]$Want)
    icacls $Path /inheritance:r | Out-Null
    # Remove every explicit entry, including the owner entry without (I) created via CREATOR OWNER (LL-090).
    $ids = @((Get-Acl -LiteralPath $Path).Access | ForEach-Object { $_.IdentityReference.Value } | Sort-Object -Unique)
    foreach ($id in $ids) { icacls $Path /remove:g $id | Out-Null }
    $grants = foreach ($k in $Want.Keys) { "$($k):(OI)(CI)$($Want[$k])" }
    icacls $Path /grant:r @grants | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls failed on $Path" }
}
$aclFunctions = "function Test-CleanAcl {${function:Test-CleanAcl}}`nfunction Set-CleanAcl {${function:Set-CleanAcl}}"

# ---------------------------------------------------------------- 1. Account
Write-Host "`n--- 1. Account $svcAccount" -ForegroundColor Cyan
$svcOu = @(Get-ADOrganizationalUnit -Filter "Name -eq 'Service Accounts'")
if ($svcOu.Count -ne 1) { throw "Expected exactly one OU 'Service Accounts', found $($svcOu.Count)" }

$user = Get-ADUser -Filter "SamAccountName -eq '$svc'" -Properties Description, PasswordNeverExpires, CannotChangePassword, MemberOf
if (-not $user) {
    $p1 = Read-Host -AsSecureString 'Password'
    $p2 = Read-Host -AsSecureString 'Confirm password'
    if ([Net.NetworkCredential]::new('', $p1).Password -cne [Net.NetworkCredential]::new('', $p2).Password) {
        throw 'Passwords do not match - nothing created'
    }
    New-ADUser -Name $svc -SamAccountName $svc -UserPrincipalName "$svc@$($domain.DNSRoot)" `
        -Path $svcOu[0].DistinguishedName -AccountPassword $p1 -Enabled $true `
        -PasswordNeverExpires $true -CannotChangePassword $true -Description $svcDesc
    $script:svcCred = [pscredential]::new($svcAccount, $p1)
    Remove-Variable p1, p2
    "[+] $svc created in $($svcOu[0].DistinguishedName)"
} else {
    if ($user.DistinguishedName -notlike "*,$($svcOu[0].DistinguishedName)") { "[!] $svc is not in OU 'Service Accounts': $($user.DistinguishedName)" }
    if (-not $user.Enabled)              { Enable-ADAccount $svc;                     "[+] $svc enabled" }             else { "[=] $svc enabled" }
    if (-not $user.PasswordNeverExpires) { Set-ADUser $svc -PasswordNeverExpires $true; "[+] PasswordNeverExpires set" } else { "[=] PasswordNeverExpires" }
    if (-not $user.CannotChangePassword) { Set-ADUser $svc -CannotChangePassword $true; "[+] CannotChangePassword set" } else { "[=] CannotChangePassword" }
    if ($user.Description -ne $svcDesc)  { Set-ADUser $svc -Description $svcDesc;       "[+] description updated" }      else { "[=] description" }
    if (@($user.MemberOf).Count -ne 0)   { "[!] $svc is a member of domain groups - expected none (D-080)" }               else { "[=] no domain groups" }
}

# ---------------------------------------------------------------- 2. BK01: disk, folders, ACL, shares
Write-Host "`n--- 2. $BackupServer : disk, folders, ACL, shares" -ForegroundColor Cyan
Invoke-Command -ComputerName $BackupServer -ArgumentList $aclFunctions, $BackupDiskGB, $svcAccount, $fsAccount {
    param($Fns, $DiskGB, $SvcAccount, $FsAccount)
    . ([scriptblock]::Create($Fns))

    # Disk E: "Backup" - chosen by state and size, never by number (LL-047)
    $e = Get-Volume -DriveLetter E -ErrorAction SilentlyContinue
    if ($e -and $e.FileSystemLabel -eq 'Backup') {
        "[=] E: '$($e.FileSystemLabel)' $([math]::Round($e.Size/1GB)) GB"
    } elseif ($e) {
        throw "E: exists with label '$($e.FileSystemLabel)' - not touching it"
    } else {
        $raw = @(Get-Disk | Where-Object { $_.PartitionStyle -eq 'RAW' -and [math]::Round($_.Size/1GB) -eq $DiskGB })
        if ($raw.Count -ne 1) { throw "Expected exactly one RAW $DiskGB GB disk, found $($raw.Count)" }
        $raw[0] | Initialize-Disk -PartitionStyle GPT -PassThru | New-Partition -UseMaximumSize -DriveLetter E |
            Format-Volume -FileSystem NTFS -NewFileSystemLabel Backup -Confirm:$false | Out-Null
        "[+] E: 'Backup' created on disk $($raw[0].Number)"
    }

    if ((Get-WindowsFeature FS-FileServer).InstallState -eq 'Installed') { '[=] FS-FileServer' }
    else { Install-WindowsFeature FS-FileServer | Out-Null; '[+] FS-FileServer installed' }

    $items = @(
        @{ Share = 'Backup$'; Path = 'E:\Backup'; Account = $SvcAccount },
        @{ Share = 'Status$'; Path = 'E:\Status'; Account = $FsAccount }
    )
    foreach ($i in $items) {
        if (Test-Path -LiteralPath $i.Path) { "[=] folder $($i.Path)" }
        else { New-Item -ItemType Directory -Path $i.Path | Out-Null; "[+] folder $($i.Path)" }

        $want = @{ 'NT AUTHORITY\SYSTEM' = 'F'; 'BUILTIN\Administrators' = 'F'; ($i.Account) = 'M' }
        if (Test-CleanAcl -Path $i.Path -Want $want) { "[=] NTFS $($i.Path): SYSTEM F, Administrators F, $($i.Account) M" }
        else {
            Set-CleanAcl -Path $i.Path -Want $want
            if (-not (Test-CleanAcl -Path $i.Path -Want $want)) { throw "ACL on $($i.Path) still not clean" }
            "[+] NTFS $($i.Path) set: SYSTEM F, Administrators F, $($i.Account) M"
        }

        $s = Get-SmbShare -Name $i.Share -ErrorAction SilentlyContinue
        if (-not $s) {
            New-SmbShare -Name $i.Share -Path $i.Path -FullAccess 'BUILTIN\Administrators' -ChangeAccess $i.Account -EncryptData $true | Out-Null
            "[+] share $($i.Share) created"
        } else {
            if ($s.Path -ne $i.Path) { throw "Share $($i.Share) points to $($s.Path), expected $($i.Path)" }
            if ($s.EncryptData) { "[=] $($i.Share) EncryptData" }
            else { Set-SmbShare -Name $i.Share -EncryptData $true -Force; "[+] $($i.Share) EncryptData enabled" }

            $wantShare = @{ 'BUILTIN\Administrators' = 'Full'; ($i.Account) = 'Change' }
            $acc = @(Get-SmbShareAccess -Name $i.Share)
            foreach ($a in $acc) {
                $ok = $wantShare.ContainsKey($a.AccountName) -and "$($a.AccessRight)" -eq $wantShare[$a.AccountName] -and "$($a.AccessControlType)" -eq 'Allow'
                if (-not $ok) { Revoke-SmbShareAccess -Name $i.Share -AccountName $a.AccountName -Force | Out-Null; "[+] $($i.Share): removed $($a.AccountName) $($a.AccessRight)" }
            }
            foreach ($k in $wantShare.Keys) {
                $has = @(Get-SmbShareAccess -Name $i.Share | Where-Object { $_.AccountName -eq $k -and "$($_.AccessRight)" -eq $wantShare[$k] -and "$($_.AccessControlType)" -eq 'Allow' })
                if ($has.Count -eq 1) { "[=] $($i.Share): $k $($wantShare[$k])" }
                else { Grant-SmbShareAccess -Name $i.Share -AccountName $k -AccessRight $wantShare[$k] -Force | Out-Null; "[+] $($i.Share): $k $($wantShare[$k])" }
            }
        }
    }
}

# ---------------------------------------------------------------- 3. FS01: group, VSS, WSB feature, marker
Write-Host "`n--- 3. $FileServer : Backup Operators, VSS, WSB feature, status marker" -ForegroundColor Cyan
Invoke-Command -ComputerName $FileServer -ArgumentList $aclFunctions, $svcAccount, $markerPath {
    param($Fns, $SvcAccount, $MarkerPath)
    . ([scriptblock]::Create($Fns))

    # Local Backup Operators (D-080)
    if (Get-LocalGroupMember -Group 'Backup Operators' | Where-Object Name -eq $SvcAccount) { "[=] $SvcAccount in local Backup Operators" }
    else { Add-LocalGroupMember -Group 'Backup Operators' -Member $SvcAccount; "[+] $SvcAccount added to local Backup Operators" }

    # VSS shadow storage on D:, 4 GB (D-078)
    $vol = (Get-Volume -DriveLetter D).UniqueId
    $ss  = Get-CimInstance Win32_ShadowStorage | Where-Object { $_.Volume.DeviceID -eq $vol }
    if (-not $ss) {
        vssadmin add shadowstorage /for=D: /on=D: /maxsize=4GB | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'vssadmin add shadowstorage failed' }
        '[+] shadow storage D: on D:, 4 GB'
    } elseif ($ss.DiffVolume.DeviceID -ne $vol) {
        throw 'Shadow storage for D: is on another volume - check by hand'
    } elseif ($ss.MaxSpace -ne 4GB) {
        vssadmin resize shadowstorage /for=D: /on=D: /maxsize=4GB | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'vssadmin resize shadowstorage failed' }
        "[+] shadow storage resized to 4 GB (was $([math]::Round($ss.MaxSpace/1GB,2)) GB)"
    } else { '[=] shadow storage D: on D:, 4 GB' }

    # VSS task: 19:00 and 20:00, local time without offset (same format as the WSB task)
    $guid  = [regex]::Match($vol, '\{[0-9a-fA-F-]+\}').Value
    $name  = "ShadowCopyVolume$guid"
    $vArgs = "Create Shadow /AutoRetry=15 /For=$vol"
    $t     = Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue
    $times = if ($t) { ($t.Triggers | ForEach-Object { if ($_.StartBoundary.Length -eq 19) { $_.StartBoundary.Substring(11,5) } else { 'offset' } }) -join ',' }
    if ($t -and $t.Actions[0].Arguments -eq $vArgs -and $t.Principal.UserId -eq 'SYSTEM' -and $times -eq '19:00,20:00') {
        "[=] task $name (19:00, 20:00)"
    } else {
        $action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\vssadmin.exe" -Argument $vArgs
        $trig   = @((New-ScheduledTaskTrigger -Daily -At '19:00'), (New-ScheduledTaskTrigger -Daily -At '20:00'))
        $princ  = New-ScheduledTaskPrincipal -UserId 'NT AUTHORITY\SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        $set    = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 1)
        Register-ScheduledTask -TaskName $name -Action $action -Trigger $trig -Principal $princ -Settings $set -Force | Out-Null
        $t = Get-ScheduledTask -TaskName $name
        foreach ($tr in $t.Triggers) { $tr.StartBoundary = $tr.StartBoundary.Substring(0, 19) }
        Set-ScheduledTask -InputObject $t | Out-Null
        "[+] task $name registered (19:00, 20:00)"
    }

    # Windows Server Backup feature
    if ((Get-WindowsFeature Windows-Server-Backup).InstallState -eq 'Installed') { '[=] Windows-Server-Backup' }
    else { Install-WindowsFeature Windows-Server-Backup | Out-Null; '[+] Windows-Server-Backup installed' }

    # C:\Scripts - script run as SYSTEM, so only SYSTEM and Administrators may change it (D-077)
    $dir  = 'C:\Scripts'
    $want = @{ 'NT AUTHORITY\SYSTEM' = 'F'; 'BUILTIN\Administrators' = 'F' }
    if (Test-Path $dir) { "[=] folder $dir" } else { New-Item -ItemType Directory -Path $dir | Out-Null; "[+] folder $dir" }
    if (Test-CleanAcl -Path $dir -Want $want) { "[=] NTFS $($dir): SYSTEM F, Administrators F" }
    else {
        Set-CleanAcl -Path $dir -Want $want
        if (-not (Test-CleanAcl -Path $dir -Want $want)) { throw "ACL on $dir still not clean" }
        "[+] NTFS $dir set: SYSTEM F, Administrators F"
    }

    # Marker script
    $template = @'
# Write-BackupStatus.ps1 - phase 16 (D-077)
# Runs as SYSTEM on FS01 after a successful backup (event ID 4). Writes to BK01 as FS01$. No credentials.
$ErrorActionPreference = 'Stop'
$s = Get-WBSummary
[pscustomobject]@{
  Computer                 = $env:COMPUTERNAME
  LastSuccessfulBackupTime = $s.LastSuccessfulBackupTime.ToString('yyyy-MM-ddTHH:mm:sszzz')
  LastBackupResultHR       = $s.LastBackupResultHR
  NumberOfVersions         = $s.NumberOfVersions
  WrittenAt                = (Get-Date).ToString('yyyy-MM-ddTHH:mm:sszzz')
} | ConvertTo-Json | Set-Content -Path '__MARKER__' -Encoding ASCII
'@
    $code = $template.Replace('__MARKER__', $MarkerPath)
    $file = "$dir\Write-BackupStatus.ps1"
    $norm = { param($x) (($x -split "`r?`n") | Where-Object { $_ -ne '' }) -join "`n" }
    if ((Test-Path $file) -and ((& $norm (Get-Content $file -Raw)) -eq (& $norm $code))) { "[=] $file" }
    else { Set-Content -Path $file -Value $code -Encoding ASCII; "[+] $file written" }

    # Marker task: SYSTEM, event ID 4 in Microsoft-Windows-Backup, 30 s delay
    $sub   = '<QueryList><Query Id="0" Path="Microsoft-Windows-Backup"><Select Path="Microsoft-Windows-Backup">*[System[(EventID=4)]]</Select></Query></QueryList>'
    $mArgs = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File $file"
    $m     = Get-ScheduledTask -TaskPath '\paknaoo\' -TaskName 'FS01-BackupStatusMarker' -ErrorAction SilentlyContinue
    if ($m -and $m.Principal.UserId -eq 'SYSTEM' -and $m.Triggers[0].Subscription -eq $sub -and $m.Triggers[0].Delay -eq 'PT30S' -and $m.Actions[0].Arguments -eq $mArgs) {
        '[=] task \paknaoo\FS01-BackupStatusMarker'
    } else {
        $cls  = Get-CimClass -Namespace Root/Microsoft/Windows/TaskScheduler -ClassName MSFT_TaskEventTrigger
        $trig = New-CimInstance -CimClass $cls -ClientOnly
        $trig.Subscription = $sub
        $trig.Delay        = 'PT30S'
        $trig.Enabled      = $true
        $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $mArgs
        $princ  = New-ScheduledTaskPrincipal -UserId 'NT AUTHORITY\SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        $set    = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
        Register-ScheduledTask -TaskPath '\paknaoo\' -TaskName 'FS01-BackupStatusMarker' -Action $action -Trigger $trig -Principal $princ -Settings $set -Force | Out-Null
        '[+] task \paknaoo\FS01-BackupStatusMarker registered'
    }
}

# ---------------------------------------------------------------- 4. FS01: WSB policy (D-079)
Write-Host "`n--- 4. $FileServer : Windows Server Backup policy" -ForegroundColor Cyan
$policyOk = Invoke-Command -ComputerName $FileServer -ArgumentList $target, $BackupTime {
    param($Target, $Time)
    $p = Get-WBPolicy -ErrorAction SilentlyContinue
    if (-not $p) { return $false }
    (($p.VolumesToBackup | ForEach-Object { $_.MountPath }) -join ',') -eq 'D:' -and
    (($p.BackupTargets   | ForEach-Object { $_.Path })      -join ',') -eq $Target -and
    "$($p.VssBackupOptions)" -eq 'VssCopyBackup' -and
    (($p.Schedule | ForEach-Object { $_.ToString('HH:mm') }) -join ',') -eq $Time -and
    -not $p.BMR -and -not $p.SystemState
}
if ($policyOk) {
    "[=] WSB policy: D:, $target, VssCopyBackup, $BackupTime"
} else {
    $c = Get-SvcCredential
    Invoke-Command -ComputerName $FileServer -ArgumentList $c, $target, $BackupTime {
        param($Cred, $Target, $Time)
        # Check the password before saving it in the policy (a typo would lock the account, INC001)
        try {
            New-PSDrive -Name WBT -PSProvider FileSystem -Root $Target -Credential $Cred -ErrorAction Stop | Out-Null
        } catch { throw "Cannot connect to $Target as $($Cred.UserName): $($_.Exception.Message)" }
        finally { Remove-PSDrive WBT -ErrorAction SilentlyContinue }

        $p = New-WBPolicy
        Add-WBVolume -Policy $p -Volume (Get-WBVolume -VolumePath 'D:') | Out-Null
        Add-WBBackupTarget -Policy $p -Target (New-WBBackupTarget -NetworkPath $Target -Credential $Cred) -WarningAction SilentlyContinue | Out-Null
        Set-WBVssBackupOptions -Policy $p -VssCopyBackup
        Set-WBSchedule -Policy $p -Schedule ([datetime]$Time) | Out-Null
        Set-WBPolicy -Policy $p -Force
        "[+] WSB policy written: D:, $Target, VssCopyBackup, $Time"
    }
}
$script:svcCred = $null

Write-Host "`nDone. Second run must show only [=]." -ForegroundColor Green
