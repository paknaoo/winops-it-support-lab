#Requires -Modules ActiveDirectory, GroupPolicy
<#
.SYNOPSIS
    Phase 14 - Windows LAPS policies for workstations and member servers.

.DESCRIPTION
    Creates and links two GPOs that configure Windows LAPS through its policy
    registry key (HKLM\Software\Microsoft\Windows\CurrentVersion\Policies\LAPS):

      GPO-WKS-LAPS -> OU=Workstations
        managed account : wksadmin (D-028)
        decryptor       : GG_IT_HELPDESK
      GPO-SRV-LAPS -> OU=Servers
        managed account : built-in Administrator (default, RID 500)
        decryptor       : GG_IT_SYSADMINS

    Common settings:
      BackupDirectory                = 2  (Active Directory)
      PasswordAgeDays                = 30
      PasswordLength                 = 20
      PasswordComplexity             = 4  (upper, lower, digits, specials)
      ADPasswordEncryptionEnabled    = 1
      ADEncryptedPasswordHistorySize = 6
    Post-authentication actions are left at the Windows default
    (reset the password and log off 24 hours after the managed account is used).

    Domain controllers are out of scope: no LAPS policy is linked to them,
    so the DSRM password is not managed by LAPS.

    The decryptor is written as a SID so clients do not depend on name
    resolution. Settings are written before the link is created, so no client
    ever applies a half-configured GPO.

.NOTES
    Repo   : winops-it-support-lab / scripts
    Run on : WKS-001 as PAKNAOO\Administrator (RSAT: AD and Group Policy modules)
    Safe to re-run: existing GPOs, values and links are compared and skipped.
    No secrets in this file.
#>

$ErrorActionPreference = 'Stop'

$domainDN = (Get-ADDomain).DistinguishedName
$rootOU   = "OU=PAKNAOO,$domainDN"
$lapsKey  = 'HKLM\Software\Microsoft\Windows\CurrentVersion\Policies\LAPS'

$policies = @(
    @{
        Name      = 'GPO-WKS-LAPS'
        Target    = "OU=Workstations,OU=Computers,$rootOU"
        Decryptor = 'GG_IT_HELPDESK'
        Account   = 'wksadmin'
        Comment   = 'Windows LAPS for workstations: wksadmin, backup to AD, encrypted, decryptor GG_IT_HELPDESK (phase 14)'
    }
    @{
        Name      = 'GPO-SRV-LAPS'
        Target    = "OU=Servers,OU=Computers,$rootOU"
        Decryptor = 'GG_IT_SYSADMINS'
        Account   = $null
        Comment   = 'Windows LAPS for member servers: built-in Administrator, backup to AD, encrypted, decryptor GG_IT_SYSADMINS (phase 14)'
    }
)

$common = [ordered]@{
    BackupDirectory                = 2
    PasswordAgeDays                = 30
    PasswordLength                 = 20
    PasswordComplexity             = 4
    ADPasswordEncryptionEnabled    = 1
    ADEncryptedPasswordHistorySize = 6
}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function Set-PolicyValue {
    param([string]$Gpo, [string]$Name, [ValidateSet('DWord', 'String')][string]$Type, $Value)
    $current = $null
    try {
        $current = (Get-GPRegistryValue -Name $Gpo -Key $lapsKey -ValueName $Name -ErrorAction Stop).Value
    } catch { }
    if ($null -ne $current -and "$current".TrimEnd([char]0) -eq "$Value") {
        Write-Host "[=] VAL  $Gpo  $Name = $Value"
    } else {
        Set-GPRegistryValue -Name $Gpo -Key $lapsKey -ValueName $Name -Type $Type -Value $Value | Out-Null
        Write-Host "[+] VAL  $Gpo  $Name = $Value"
    }
}

# ---------------------------------------------------------------------------
# GPOs, settings, links
# ---------------------------------------------------------------------------
foreach ($p in $policies) {

    if (Get-GPO -All | Where-Object DisplayName -eq $p.Name) {
        Write-Host "[=] GPO  $($p.Name)"
    } else {
        New-GPO -Name $p.Name -Comment $p.Comment | Out-Null
        Write-Host "[+] GPO  $($p.Name)"
    }

    foreach ($k in $common.Keys) {
        Set-PolicyValue -Gpo $p.Name -Name $k -Type DWord -Value $common[$k]
    }

    $sid = (Get-ADGroup -Identity $p.Decryptor).SID.Value
    Write-Host "     decryptor $($p.Decryptor) = $sid"
    Set-PolicyValue -Gpo $p.Name -Name 'ADPasswordEncryptionPrincipal' -Type String -Value $sid

    if ($p.Account) {
        Set-PolicyValue -Gpo $p.Name -Name 'AdministratorAccountName' -Type String -Value $p.Account
    }

    $linked = (Get-GPInheritance -Target $p.Target).GpoLinks | Where-Object DisplayName -eq $p.Name
    if ($linked) {
        Write-Host "[=] LINK $($p.Name) -> $($p.Target)"
    } else {
        New-GPLink -Name $p.Name -Target $p.Target -LinkEnabled Yes | Out-Null
        Write-Host "[+] LINK $($p.Name) -> $($p.Target)"
    }
}

Write-Host 'Done.'
