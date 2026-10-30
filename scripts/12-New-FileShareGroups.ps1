#Requires -Modules ActiveDirectory
<#
.SYNOPSIS
    Phase 12 - creates domain local groups for FS01 file shares (AGDLP) and nests the global groups.

.DESCRIPTION
    AGDLP: user Accounts -> Global groups (GG_*) -> Domain Local groups (DL_FS_*) -> NTFS Permissions.

    Domain local groups (OU=Security,OU=Groups,OU=PAKNAOO):
      DL_FS_Company_RW        <- all six department GG_* groups
      DL_FS_<Dept>_RW  (x6)   <- GG_<DEPT>
      DL_FS_Finance_RO        <- GG_MANAGEMENT  (management can read Finance, cannot write)

.NOTES
    Repo   : winops-it-support-lab / scripts
    Run on : WKS-001 (RSAT) as PAKNAOO\Administrator (build phase)
    Safe to re-run: existing groups and memberships are skipped.
    No secrets in this file.
#>

$ErrorActionPreference = 'Stop'

$domainDN = (Get-ADDomain).DistinguishedName
$groupOU  = "OU=Security,OU=Groups,OU=PAKNAOO,$domainDN"

$departments = 'Management', 'Finance', 'Sales', 'Operations', 'HR', 'IT'

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function New-DLGroupIfMissing {
    param([string]$Name, [string]$Description)
    if (Get-ADGroup -Filter "SamAccountName -eq '$Name'") {
        Write-Host "[=] GRP  $Name"
    } else {
        New-ADGroup -Name $Name -SamAccountName $Name -GroupCategory Security `
            -GroupScope DomainLocal -Path $groupOU -Description $Description
        Write-Host "[+] GRP  $Name"
    }
}

function Add-MemberIfMissing {
    param([string]$Group, [string]$Member)
    $isMember = Get-ADGroupMember -Identity $Group |
        Where-Object { $_.SamAccountName -eq $Member }
    if ($isMember) {
        Write-Host "[=] MBR  $Member -> $Group"
    } else {
        Add-ADGroupMember -Identity $Group -Members $Member
        Write-Host "[+] MBR  $Member -> $Group"
    }
}

# ---------------------------------------------------------------------------
# 1. Domain local groups
# ---------------------------------------------------------------------------
Write-Host "`n=== Domain local groups ==="
New-DLGroupIfMissing -Name 'DL_FS_Company_RW' -Description 'FS01 \\FS01\Company - Modify (all staff)'
foreach ($d in $departments) {
    New-DLGroupIfMissing -Name "DL_FS_$($d)_RW" -Description "FS01 \\FS01\Departments\$d - Modify"
}
New-DLGroupIfMissing -Name 'DL_FS_Finance_RO' -Description 'FS01 \\FS01\Departments\Finance - Read only'

# ---------------------------------------------------------------------------
# 2. Nesting global groups into domain local groups
# ---------------------------------------------------------------------------
Write-Host "`n=== Nesting GG -> DL ==="
foreach ($d in $departments) {
    $gg = "GG_$($d.ToUpper())"
    Add-MemberIfMissing -Group 'DL_FS_Company_RW' -Member $gg
    Add-MemberIfMissing -Group "DL_FS_$($d)_RW"  -Member $gg
}
Add-MemberIfMissing -Group 'DL_FS_Finance_RO' -Member 'GG_MANAGEMENT'

Write-Host "`nDone."
