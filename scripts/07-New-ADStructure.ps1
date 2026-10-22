#Requires -Modules ActiveDirectory
<#
.SYNOPSIS
    Phase 07 - creates the PAKNAOO OU structure, groups and user accounts.

.DESCRIPTION
    - Root OU "PAKNAOO" with: Users (6 department OUs), Admin Accounts,
      Computers (Workstations / Servers), Groups (Security / Distribution),
      Service Accounts, Disabled Objects.
    - Global security groups per department (GG_<DEPT>), GG_IT_HELPDESK,
      distribution group DG_ALL_STAFF.
    - 25 standard users (firstname.lastname), 4 separate admin accounts
      for IT staff (adm-firstname.lastname), 1 disabled leaver account.
    - Redirects the default computers container to OU=Workstations.

.NOTES
    Repo   : winops-it-support-lab / scripts
    Run on : DC01 as PAKNAOO\Administrator (break-glass, build phase only)
    Safe to re-run: existing objects are skipped, nothing is overwritten.
    No secrets in this file: initial passwords are prompted at runtime.
#>

$ErrorActionPreference = 'Stop'

$domain   = Get-ADDomain
$domainDN = $domain.DistinguishedName
$dnsRoot  = $domain.DNSRoot
$rootOU   = "OU=PAKNAOO,$domainDN"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function New-OUIfMissing {
    param([string]$Name, [string]$Path)
    $dn = "OU=$Name,$Path"
    if (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$dn'") {
        Write-Host "[=] OU   $dn"
    } else {
        New-ADOrganizationalUnit -Name $Name -Path $Path -ProtectedFromAccidentalDeletion $true
        Write-Host "[+] OU   $dn"
    }
    return $dn
}

function New-GroupIfMissing {
    param(
        [string]$Name,
        [string]$Path,
        [string]$Category = 'Security',
        [string]$Scope = 'Global',
        [string]$Description
    )
    if (Get-ADGroup -Filter "SamAccountName -eq '$Name'") {
        Write-Host "[=] GRP  $Name"
    } else {
        New-ADGroup -Name $Name -SamAccountName $Name -GroupCategory $Category `
            -GroupScope $Scope -Path $Path -Description $Description
        Write-Host "[+] GRP  $Name"
    }
}

function Add-MemberIfMissing {
    param([string]$Group, [string]$Member)
    $isMember = Get-ADGroupMember -Identity $Group |
        Where-Object { $_.SamAccountName -eq $Member }
    if (-not $isMember) {
        Add-ADGroupMember -Identity $Group -Members $Member
        Write-Host "[+] MBR  $Member -> $Group"
    }
}

function New-UserIfMissing {
    param(
        [string]$First,
        [string]$Last,
        [string]$Dept,
        [string]$Title,
        [string]$Path,
        [securestring]$Password,
        [string]$Prefix = '',
        [bool]$Enabled = $true,
        [string]$Description
    )
    $sam = ($Prefix + $First + '.' + $Last).ToLower()
    if ($sam.Length -gt 20) { throw "sAMAccountName '$sam' exceeds the 20 character limit" }

    if (Get-ADUser -Filter "SamAccountName -eq '$sam'") {
        Write-Host "[=] USR  $sam"
        return $sam
    }

    $display = if ($Prefix) { "$First $Last (Admin)" } else { "$First $Last" }
    $params = @{
        Name                  = $display
        GivenName             = $First
        Surname               = $Last
        DisplayName           = $display
        SamAccountName        = $sam
        UserPrincipalName     = "$sam@$dnsRoot"
        Department            = $Dept
        Title                 = $Title
        Company               = 'paknaoo'
        Path                  = $Path
        AccountPassword       = $Password
        Enabled               = $Enabled
        ChangePasswordAtLogon = $true
    }
    if ($Description) { $params.Description = $Description }

    New-ADUser @params
    Write-Host "[+] USR  $sam"
    return $sam
}

# ---------------------------------------------------------------------------
# Data
# ---------------------------------------------------------------------------
$departments = 'Management', 'Finance', 'Sales', 'Operations', 'HR', 'IT'

$users = @(
    @{ First = 'James';   Last = 'Whitfield'; Dept = 'Management'; Title = 'Managing Director' }
    @{ First = 'Sarah';   Last = 'Kerr';      Dept = 'Management'; Title = 'Commercial Director' }

    @{ First = 'Fiona';   Last = 'Grant';     Dept = 'Finance';    Title = 'Finance Manager' }
    @{ First = 'David';   Last = 'Okafor';    Dept = 'Finance';    Title = 'Accountant' }
    @{ First = 'Priya';   Last = 'Shah';      Dept = 'Finance';    Title = 'Accounts Assistant' }
    @{ First = 'Thomas';  Last = 'Reid';      Dept = 'Finance';    Title = 'Payroll Officer' }

    @{ First = 'Liam';    Last = 'Murray';    Dept = 'Sales';      Title = 'Sales Manager' }
    @{ First = 'Chloe';   Last = 'Bennett';   Dept = 'Sales';      Title = 'Account Manager' }
    @{ First = 'Ryan';    Last = 'Doyle';     Dept = 'Sales';      Title = 'Account Manager' }
    @{ First = 'Aisha';   Last = 'Rahman';    Dept = 'Sales';      Title = 'Sales Executive' }
    @{ First = 'Callum';  Last = 'Fraser';    Dept = 'Sales';      Title = 'Sales Executive' }
    @{ First = 'Megan';   Last = 'Hughes';    Dept = 'Sales';      Title = 'Sales Coordinator' }

    @{ First = 'Gary';    Last = 'Stewart';   Dept = 'Operations'; Title = 'Operations Manager' }
    @{ First = 'Natalie'; Last = 'Ross';      Dept = 'Operations'; Title = 'Shift Supervisor' }
    @{ First = 'Kieran';  Last = 'Walsh';     Dept = 'Operations'; Title = 'Shift Supervisor' }
    @{ First = 'Emma';    Last = 'Lindsay';   Dept = 'Operations'; Title = 'Production Planner' }
    @{ First = 'Daniel';  Last = 'Novak';     Dept = 'Operations'; Title = 'Warehouse Operative' }
    @{ First = 'Rachel';  Last = 'Hunter';    Dept = 'Operations'; Title = 'Logistics Coordinator' }

    @{ First = 'Laura';   Last = 'McKenzie';  Dept = 'HR';         Title = 'HR Manager' }
    @{ First = 'Hannah';  Last = 'Cole';      Dept = 'HR';         Title = 'HR Advisor' }
    @{ First = 'Mark';    Last = 'Sinclair';  Dept = 'HR';         Title = 'HR Administrator' }

    @{ First = 'Jamie';   Last = 'Robertson'; Dept = 'IT';         Title = 'IT Manager' }
    @{ First = 'Sophie';  Last = 'Clarke';    Dept = 'IT';         Title = 'Systems Administrator' }
    @{ First = 'Ewan';    Last = 'Campbell';  Dept = 'IT';         Title = 'IT Support Technician' }
    @{ First = 'Nadia';   Last = 'Kowalski';  Dept = 'IT';         Title = 'IT Support Technician' }
)

# ---------------------------------------------------------------------------
# Passwords (prompted, never stored)
# ---------------------------------------------------------------------------
$userPwd  = Read-Host -AsSecureString -Prompt 'Initial password for standard users (min 14 chars)'
$adminPwd = Read-Host -AsSecureString -Prompt 'Initial password for adm- accounts (min 14 chars, different)'

# ---------------------------------------------------------------------------
# 1. OU structure
# ---------------------------------------------------------------------------
Write-Host "`n=== OU structure ==="
$null       = New-OUIfMissing 'PAKNAOO'          $domainDN
$ouUsers    = New-OUIfMissing 'Users'            $rootOU
$ouAdmin    = New-OUIfMissing 'Admin Accounts'   $rootOU
$ouComp     = New-OUIfMissing 'Computers'        $rootOU
$ouWks      = New-OUIfMissing 'Workstations'     $ouComp
$null       = New-OUIfMissing 'Servers'          $ouComp
$ouGroups   = New-OUIfMissing 'Groups'           $rootOU
$ouGrpSec   = New-OUIfMissing 'Security'         $ouGroups
$ouGrpDist  = New-OUIfMissing 'Distribution'     $ouGroups
$null       = New-OUIfMissing 'Service Accounts' $rootOU
$ouDisabled = New-OUIfMissing 'Disabled Objects' $rootOU

$deptOU = @{}
foreach ($d in $departments) {
    $deptOU[$d] = New-OUIfMissing $d $ouUsers
}

# ---------------------------------------------------------------------------
# 2. Groups
# ---------------------------------------------------------------------------
Write-Host "`n=== Groups ==="
foreach ($d in $departments) {
    New-GroupIfMissing -Name ("GG_" + $d.ToUpper()) -Path $ouGrpSec `
        -Description "All $d department staff"
}
New-GroupIfMissing -Name 'GG_IT_HELPDESK' -Path $ouGrpSec `
    -Description 'Helpdesk delegation: password reset, unlock, force change (phase 14)'
New-GroupIfMissing -Name 'DG_ALL_STAFF' -Path $ouGrpDist -Category 'Distribution' `
    -Scope 'Universal' -Description 'All staff distribution list'

# ---------------------------------------------------------------------------
# 3. Standard users
# ---------------------------------------------------------------------------
Write-Host "`n=== Standard users ==="
foreach ($u in $users) {
    $sam = New-UserIfMissing -First $u.First -Last $u.Last -Dept $u.Dept -Title $u.Title `
        -Path $deptOU[$u.Dept] -Password $userPwd
    Add-MemberIfMissing -Group ("GG_" + $u.Dept.ToUpper()) -Member $sam
    Add-MemberIfMissing -Group 'DG_ALL_STAFF' -Member $sam
}

# ---------------------------------------------------------------------------
# 4. Admin accounts (IT staff only, no privileged group membership yet)
# ---------------------------------------------------------------------------
Write-Host "`n=== Admin accounts ==="
foreach ($u in ($users | Where-Object { $_.Dept -eq 'IT' })) {
    $null = New-UserIfMissing -First $u.First -Last $u.Last -Dept 'IT' `
        -Title "$($u.Title) (admin account)" -Path $ouAdmin -Password $adminPwd -Prefix 'adm-' `
        -Description 'Separate admin account. No standing privileged membership; rights delegated in phase 14.'
}

# ---------------------------------------------------------------------------
# 5. Leaver (disabled, no group membership)
# ---------------------------------------------------------------------------
Write-Host "`n=== Leaver ==="
$null = New-UserIfMissing -First 'Peter' -Last 'Dunn' -Dept 'Sales' -Title 'Sales Executive' `
    -Path $ouDisabled -Password $userPwd -Enabled $false `
    -Description 'Leaver - account disabled as part of offboarding'

# ---------------------------------------------------------------------------
# 6. Default location for newly joined computers
# ---------------------------------------------------------------------------
Write-Host "`n=== Computers container ==="
if ((Get-ADDomain).ComputersContainer -ne $ouWks) {
    redircmp $ouWks | Out-Host
} else {
    Write-Host "[=] Computers container already $ouWks"
}

Write-Host "`nDone."
