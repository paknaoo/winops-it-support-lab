#Requires -Modules ActiveDirectory
<#
.SYNOPSIS
    Phase 14 - role groups and delegated administration in the PAKNAOO OU tree.

.DESCRIPTION
    - Creates GG_IT_SYSADMINS and nests it in GG_IT_HELPDESK, so system
      administrators also hold every help desk right.
    - Role membership of the adm- accounts (D-019):
        GG_IT_HELPDESK  : adm-ewan.campbell, adm-nadia.kowalski
        GG_IT_SYSADMINS : adm-sophie.clarke, adm-jamie.robertson
    - GG_IT_HELPDESK on OU=Users, user objects only:
        Reset Password, read/write lockoutTime (unlock),
        read/write pwdLastSet (must change password at next logon).
    - GG_IT_HELPDESK: read/write 'member' on the six department GG_* groups
      only - not on GG_IT_* role groups and not on DL_FS_* resource groups.
    - Computer accounts and domain join:
        GG_IT_HELPDESK  in OU=Workstations
        GG_IT_SYSADMINS in OU=Servers
      (create/delete computer objects, reset password, account restrictions,
       validated writes to DNS host name and SPN).
    - ms-DS-MachineAccountQuota set to 0: ordinary users can no longer
      join computers (D-029).

.NOTES
    Repo   : winops-it-support-lab / scripts
    Run on : WKS-001 as PAKNAOO\Administrator (RSAT: AD module and dsacls.exe)
    Safe to re-run: existing groups, memberships and delegations are skipped.
    No secrets in this file.
#>

$ErrorActionPreference = 'Stop'

$domain   = Get-ADDomain
$domainDN = $domain.DistinguishedName
$nb       = $domain.NetBIOSName
$rootOU   = "OU=PAKNAOO,$domainDN"
$ouUsers  = "OU=Users,$rootOU"
$ouGrpSec = "OU=Security,OU=Groups,$rootOU"
$ouWks    = "OU=Workstations,OU=Computers,$rootOU"
$ouSrv    = "OU=Servers,OU=Computers,$rootOU"

$helpdesk  = 'GG_IT_HELPDESK'
$sysadmins = 'GG_IT_SYSADMINS'

$roles = @(
    @{ Group = $helpdesk;  Members = 'adm-ewan.campbell', 'adm-nadia.kowalski' }
    @{ Group = $sysadmins; Members = 'adm-sophie.clarke', 'adm-jamie.robertson' }
)

$deptGroups = 'GG_MANAGEMENT', 'GG_FINANCE', 'GG_SALES', 'GG_OPERATIONS', 'GG_HR', 'GG_IT'

# Rights needed to create a computer account and join a machine with it
$joinRules = @(
    @{ Inherit = $null; Perm = 'CCDC;computer' }
    @{ Inherit = 'S';   Perm = 'CA;Reset Password;computer' }
    @{ Inherit = 'S';   Perm = 'RPWP;Account Restrictions;computer' }
    @{ Inherit = 'S';   Perm = 'WS;Validated write to DNS host name;computer' }
    @{ Inherit = 'S';   Perm = 'WS;Validated write to service principal name;computer' }
)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function Test-ExplicitAce {
    param([string]$ObjectDN, [string]$Group)
    $id = "$nb\$Group"
    [bool]((Get-Acl "AD:$ObjectDN").Access |
        Where-Object { -not $_.IsInherited -and $_.IdentityReference.Value -eq $id })
}

function Grant-Delegation {
    # Applies all rules for one group on one object. If the group already has
    # an explicit ACE on the object, the whole set is skipped (re-run safety).
    param([string]$ObjectDN, [string]$Group, [object[]]$Rules)
    if (Test-ExplicitAce -ObjectDN $ObjectDN -Group $Group) {
        Write-Host "[=] ACE  $Group on $ObjectDN"
        return
    }
    foreach ($r in $Rules) {
        $dsArgs = @($ObjectDN)
        if ($r.Inherit) { $dsArgs += "/I:$($r.Inherit)" }
        $dsArgs += '/G', "$nb\${Group}:$($r.Perm)"
        $out = & dsacls.exe @dsArgs 2>&1
        if ($LASTEXITCODE -ne 0) {
            $out | Select-Object -Last 5 | ForEach-Object { Write-Host $_ }
            throw "dsacls failed: $Group '$($r.Perm)' on $ObjectDN"
        }
    }
    Write-Host "[+] ACE  $Group on $ObjectDN ($(($Rules | ForEach-Object { $_.Perm }) -join ' | '))"
}

function Add-MemberIfMissing {
    param([string]$Group, [string]$Member)
    $current = Get-ADGroupMember -Identity $Group | Select-Object -ExpandProperty SamAccountName
    if ($current -contains $Member) {
        Write-Host "[=] MEM  $Member in $Group"
    } else {
        Add-ADGroupMember -Identity $Group -Members $Member
        Write-Host "[+] MEM  $Member in $Group"
    }
}

if (-not (Get-Command dsacls.exe -ErrorAction SilentlyContinue)) {
    throw 'dsacls.exe not found - RSAT AD DS tools are required.'
}

# ---------------------------------------------------------------------------
# 1. Role groups and membership
# ---------------------------------------------------------------------------
if (Get-ADGroup -Filter "Name -eq '$sysadmins'") {
    Write-Host "[=] GRP  $sysadmins"
} else {
    New-ADGroup -Name $sysadmins -SamAccountName $sysadmins -Path $ouGrpSec `
        -GroupScope Global -GroupCategory Security `
        -Description 'Systems administration: server computer accounts, LAPS on servers (phase 14). Nested in GG_IT_HELPDESK.'
    Write-Host "[+] GRP  $sysadmins"
}

Set-ADGroup -Identity $helpdesk `
    -Description 'Help desk: reset password, unlock, force change on OU=Users; membership of department GG_*; workstation join (phase 14)'

Add-MemberIfMissing -Group $helpdesk -Member $sysadmins

foreach ($role in $roles) {
    foreach ($m in $role.Members) { Add-MemberIfMissing -Group $role.Group -Member $m }
}

# ---------------------------------------------------------------------------
# 2. Help desk rights on user objects in OU=Users
# ---------------------------------------------------------------------------
Grant-Delegation -ObjectDN $ouUsers -Group $helpdesk -Rules @(
    @{ Inherit = 'S'; Perm = 'CA;Reset Password;user' }
    @{ Inherit = 'S'; Perm = 'RPWP;lockoutTime;user' }
    @{ Inherit = 'S'; Perm = 'RPWP;pwdLastSet;user' }
)

# ---------------------------------------------------------------------------
# 3. Help desk manages membership of department groups only
# ---------------------------------------------------------------------------
foreach ($g in $deptGroups) {
    $gDN = (Get-ADGroup -Identity $g).DistinguishedName
    Grant-Delegation -ObjectDN $gDN -Group $helpdesk -Rules @(
        @{ Inherit = $null; Perm = 'RPWP;member' }
    )
}

# ---------------------------------------------------------------------------
# 4. Computer accounts: workstations (help desk), servers (sysadmins)
# ---------------------------------------------------------------------------
Grant-Delegation -ObjectDN $ouWks -Group $helpdesk  -Rules $joinRules
Grant-Delegation -ObjectDN $ouSrv -Group $sysadmins -Rules $joinRules

# ---------------------------------------------------------------------------
# 5. Machine account quota
# ---------------------------------------------------------------------------
$quota = (Get-ADObject $domainDN -Properties 'ms-DS-MachineAccountQuota').'ms-DS-MachineAccountQuota'
if ($quota -eq 0) {
    Write-Host '[=] MAQ  ms-DS-MachineAccountQuota = 0'
} else {
    Set-ADObject -Identity $domainDN -Replace @{ 'ms-DS-MachineAccountQuota' = 0 }
    Write-Host "[+] MAQ  ms-DS-MachineAccountQuota $quota -> 0"
}

Write-Host 'Done.'
