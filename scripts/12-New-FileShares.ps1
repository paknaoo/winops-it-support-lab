<#
.SYNOPSIS
    Phase 12 - creates folders, NTFS permissions and SMB shares on FS01.

.DESCRIPTION
    D:\Shares                   inheritance disabled; SYSTEM + Administrators Full Control only
    D:\Shares\Company           \\FS01\Company      (P:)  DL_FS_Company_RW
    D:\Shares\Departments       \\FS01\Departments  (T:)  Authenticated Users: list this folder only
    D:\Shares\Departments\<Dept>                          DL_FS_<Dept>_RW (+ DL_FS_Finance_RO on Finance)

    Permission model for a data folder (Company, each department folder):
      - this folder only        : Read & Execute + Create files + Create folders
                                  (users can add content but cannot delete or rename the folder itself)
      - subfolders and files    : Modify
    Read-only groups get Read & Execute on the folder, subfolders and files.

    Share permissions: Authenticated Users = Change, Administrators = Full.
    Access control is enforced by NTFS; Change (not Full) prevents permission changes over the network.
    Access-Based Enumeration is enabled on both shares.

    Order matters (D-068, Phase 14): D:\ carries CREATOR OWNER (OI)(CI)(IO)(F). A folder created
    while it still inherits from D:\ gets an EXPLICIT "BUILTIN\Administrators:(F)" (owner) entry,
    and breaking inheritance later does not remove it. The script therefore:
      1. creates D:\Shares and protects its ACL first,
      2. only then creates the subfolders, which inherit from D:\Shares (no CREATOR OWNER),
      3. removes such an explicit owner entry from subfolders if one exists
         (folders built by an earlier version of this script).

.NOTES
    Repo   : winops-it-support-lab / scripts
    Run on : FS01, remotely from WKS-001:
             Invoke-Command -ComputerName fs01 -FilePath C:\Scripts\12-New-FileShares.ps1
    Requires the DL_FS_* groups (12-New-FileShareGroups.ps1) to exist first.
    Safe to re-run: folders and shares are created only if missing, ACLs are re-applied idempotently.
    No secrets in this file.
#>

$ErrorActionPreference = 'Stop'

$domain      = 'PAKNAOO'
$root        = 'D:\Shares'
$departments = 'Management', 'Finance', 'Sales', 'Operations', 'HR', 'IT'

$fs = [System.Security.AccessControl.FileSystemRights]
$if = [System.Security.AccessControl.InheritanceFlags]
$pf = [System.Security.AccessControl.PropagationFlags]
$allow = [System.Security.AccessControl.AccessControlType]::Allow

$containerAndObject = $if::ContainerInherit -bor $if::ObjectInherit

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function New-FolderIfMissing {
    param([string]$Path)
    if (Test-Path $Path) {
        Write-Host "[=] DIR  $Path"
    } else {
        New-Item -ItemType Directory -Path $Path | Out-Null
        Write-Host "[+] DIR  $Path"
    }
}

function New-Rule {
    param([string]$Identity, $Rights, $Inherit, $Propagate)
    New-Object System.Security.AccessControl.FileSystemAccessRule($Identity, $Rights, $Inherit, $Propagate, $allow)
}

# Rules for a data folder where the group can add and change content but not delete the folder itself
function Get-DataFolderRules {
    param([string]$Identity)
    $thisFolder = $fs::ReadAndExecute -bor $fs::CreateFiles -bor $fs::CreateDirectories
    @(
        (New-Rule $Identity $thisFolder $if::None $pf::None),
        (New-Rule $Identity $fs::Modify $containerAndObject $pf::InheritOnly)
    )
}

function Get-ReadOnlyRules {
    param([string]$Identity)
    @( (New-Rule $Identity $fs::ReadAndExecute $containerAndObject $pf::None) )
}

function Set-FolderRules {
    param([string]$Path, [object[]]$Rules, [switch]$Protect)
    $dir = Get-Item -LiteralPath $Path
    $acl = $dir.GetAccessControl('Access')
    if ($Protect) {
        # Disable inheritance, do NOT copy inherited entries
        $acl.SetAccessRuleProtection($true, $false)
    }
    foreach ($r in $Rules) { $acl.AddAccessRule($r) }
    $dir.SetAccessControl($acl)
    Write-Host "[+] ACL  $Path"
}

# Removes an explicit, this-folder-only Full Control entry for BUILTIN\Administrators - the
# entry that CREATOR OWNER on D:\ leaves on folders created before D:\Shares was protected.
# Inherited Administrators Full Control from D:\Shares is not touched. (D-068)
function Remove-OwnerEntry {
    param([string]$Path)
    $dir = Get-Item -LiteralPath $Path
    $acl = $dir.GetAccessControl('Access')
    $extra = $acl.GetAccessRules($true, $false, [System.Security.Principal.NTAccount]) | Where-Object {
        $_.IdentityReference.Value -eq 'BUILTIN\Administrators' -and
        $_.InheritanceFlags -eq $if::None -and
        $_.FileSystemRights -eq $fs::FullControl
    }
    if ($extra) {
        foreach ($r in $extra) { $acl.RemoveAccessRuleSpecific($r) }
        $dir.SetAccessControl($acl)
        Write-Host "[-] ACE  $Path  explicit BUILTIN\Administrators:(F) removed"
    } else {
        Write-Host "[=] ACE  $Path  no explicit owner entry"
    }
}

function New-ShareIfMissing {
    param([string]$Name, [string]$Path, [string]$Description)
    if (Get-SmbShare -Name $Name -ErrorAction SilentlyContinue) {
        Write-Host "[=] SHR  \\$env:COMPUTERNAME\$Name"
    } else {
        New-SmbShare -Name $Name -Path $Path -Description $Description `
            -ChangeAccess 'NT AUTHORITY\Authenticated Users' `
            -FullAccess   'BUILTIN\Administrators' `
            -FolderEnumerationMode AccessBased | Out-Null
        Write-Host "[+] SHR  \\$env:COMPUTERNAME\$Name"
    }
}

# ---------------------------------------------------------------------------
# 0. File Server role service
# ---------------------------------------------------------------------------
Write-Host "`n=== File Server role ==="
if ((Get-WindowsFeature FS-FileServer).Installed) {
    Write-Host "[=] FS-FileServer installed"
} else {
    Install-WindowsFeature FS-FileServer | Out-Null
    Write-Host "[+] FS-FileServer installed"
}

# ---------------------------------------------------------------------------
# 1. Root folder, protected BEFORE any subfolder exists (D-068)
# ---------------------------------------------------------------------------
Write-Host "`n=== Root ==="
New-FolderIfMissing $root

# Break inheritance from D:\ (removes default Users / Authenticated Users and CREATOR OWNER entries)
Set-FolderRules -Path $root -Protect -Rules @(
    (New-Rule 'NT AUTHORITY\SYSTEM'    $fs::FullControl $containerAndObject $pf::None),
    (New-Rule 'BUILTIN\Administrators' $fs::FullControl $containerAndObject $pf::None)
)

# ---------------------------------------------------------------------------
# 2. Subfolders - now inherit only from the protected root
# ---------------------------------------------------------------------------
Write-Host "`n=== Folders ==="
$subfolders = @("$root\Company", "$root\Departments") + ($departments | ForEach-Object { "$root\Departments\$_" })
foreach ($p in $subfolders) { New-FolderIfMissing $p }

# ---------------------------------------------------------------------------
# 3. NTFS permissions on subfolders
# ---------------------------------------------------------------------------
Write-Host "`n=== NTFS ==="

# Clean-up for folders created by the earlier version of this script (no-op on a fresh build)
foreach ($p in $subfolders) { Remove-OwnerEntry $p }

# Company: all staff via DL_FS_Company_RW
Set-FolderRules -Path "$root\Company" -Rules (Get-DataFolderRules "$domain\DL_FS_Company_RW")

# Departments: authenticated users may only list this folder (ABE hides subfolders without access)
Set-FolderRules -Path "$root\Departments" -Rules @(
    (New-Rule 'NT AUTHORITY\Authenticated Users' $fs::ReadAndExecute $if::None $pf::None)
)

# Department folders
foreach ($d in $departments) {
    $rules = Get-DataFolderRules "$domain\DL_FS_$($d)_RW"
    if ($d -eq 'Finance') { $rules += Get-ReadOnlyRules "$domain\DL_FS_Finance_RO" }
    Set-FolderRules -Path "$root\Departments\$d" -Rules $rules
}

# ---------------------------------------------------------------------------
# 4. SMB shares
# ---------------------------------------------------------------------------
Write-Host "`n=== SMB shares ==="
New-ShareIfMissing -Name 'Company'     -Path "$root\Company"     -Description 'Company-wide share (P:)'
New-ShareIfMissing -Name 'Departments' -Path "$root\Departments" -Description 'Department shares (T:)'

Write-Host "`nDone."
