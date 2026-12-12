<#
.SYNOPSIS
  Phase 18: audit coverage and Tier 0 separation for BK01 (D-085 to D-090).

.DESCRIPTION
  Idempotent. Run on WKS-001 in an elevated window as a domain administrator.
  Output: [=] already in place, [+] changed by this run, [!] needs attention.

  D-085  OU=Domain Controllers protected from accidental deletion
  D-086  SACL on OU=PAKNAOO: Everyone, Success, CreateChild/DeleteChild/Delete/DeleteTree/WriteProperty
  D-087  GPO-SRV-FS01-Audit-FileShare: Advanced Audit "File Share" on FS01 only (security filtering)
  D-088  GPO-CMP-SvcBackup-Deny-Logon: deny local and RDP logon for svc-backup (batch and network unchanged)
  D-089  BK01 as Tier 0: GG_T0_ADMINS (kept empty), OU=Tier0Servers, GPO-T0-LAPS, BK01 owner Domain Admins
  D-090  AD Recycle Bin: reported only; enabled only with -EnableRecycleBin (irreversible, asks for confirmation)

  Not covered: D-091 (OPNsense rule logging, FW01 GUI).

  No secrets: the script reads, stores and prints no passwords and never decrypts a LAPS password.
  The two file-based GPOs (D-087, D-088) are dedicated GPOs: the script sets their machine
  extension list to exactly the extensions they use.

.NOTES
  Version: 2026-12-12.1
#>
#Requires -Modules ActiveDirectory, GroupPolicy, LAPS
[CmdletBinding()]
param(
  [switch]$EnableRecycleBin
)

$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory, GroupPolicy, LAPS

$domain = Get-ADDomain
$dn     = $domain.DistinguishedName
$dom    = $domain.DNSRoot
$nb     = $domain.NetBIOSName
$schema = (Get-ADRootDSE).schemaNamingContext
$script:Attention = 0

function Write-State {
  param([string]$State, [string]$Text)
  if ($State -eq '!') { $script:Attention++ }
  Write-Host ('[{0}] {1}' -f $State, $Text)
}

function Get-SchemaGuid {
  param([string]$LdapName)
  $o = Get-ADObject -SearchBase $schema -LDAPFilter "(lDAPDisplayName=$LdapName)" -Properties schemaIDGUID
  [guid]::new($o.schemaIDGUID)
}

function Get-OrNewGpo {
  param([string]$Name, [string]$Comment)
  $g = Get-GPO -All | Where-Object DisplayName -eq $Name
  if ($g) { Write-State '=' "GPO $Name exists" }
  else { $g = New-GPO -Name $Name -Comment $Comment; Write-State '+' "GPO $Name created" }
  if ($g.GpoStatus -ne 'UserSettingsDisabled') {
    $g.GpoStatus = 'UserSettingsDisabled'
    Write-State '+' "GPO $Name user settings disabled"
  } else { Write-State '=' "GPO $Name user settings disabled" }
  Get-GPO -Guid $g.Id
}

function Set-GpoMachineFile {
  # Writes a settings file into the GPO in SYSVOL, sets the machine extension list
  # and raises the computer version in AD and GPT.INI together.
  param($Gpo, [string]$RelPath, [string[]]$Lines, [string]$Encoding, [string]$ExtensionNames)
  $groot  = "\\$dom\SYSVOL\$dom\Policies\{$($Gpo.Id)}"
  $file   = Join-Path $groot $RelPath
  $adPath = "CN={$($Gpo.Id)},CN=Policies,CN=System,$dn"
  $ad     = Get-ADObject -Identity $adPath -Properties gPCMachineExtensionNames, versionNumber
  $same   = (Test-Path $file) -and (((Get-Content $file) -join "`n") -ceq ($Lines -join "`n"))
  $extOk  = $ad.gPCMachineExtensionNames -eq $ExtensionNames
  if ($same -and $extOk -and [int]$ad.versionNumber -ge 1) {
    Write-State '=' "$($Gpo.DisplayName): $RelPath"
    return
  }
  New-Item -ItemType Directory -Path (Split-Path $file) -Force | Out-Null
  Set-Content -Path $file -Value $Lines -Encoding $Encoding
  $ver = [int]$ad.versionNumber + 1
  $gpt = Join-Path $groot 'GPT.INI'
  (Get-Content $gpt) -replace '^Version=\d+', "Version=$ver" | Set-Content $gpt -Encoding ASCII
  Set-ADObject -Identity $adPath -Replace @{ gPCMachineExtensionNames = $ExtensionNames; versionNumber = $ver }
  Write-State '+' "$($Gpo.DisplayName): $RelPath written, computer version $ver"
}

function Set-Link {
  param([string]$Name, [string]$Target)
  $l = (Get-GPInheritance -Target $Target).GpoLinks | Where-Object DisplayName -eq $Name
  if (-not $l) {
    New-GPLink -Name $Name -Target $Target -LinkEnabled Yes | Out-Null
    Write-State '+' "link $Name -> $Target"
  } elseif (-not $l.Enabled) {
    Set-GPLink -Name $Name -Target $Target -LinkEnabled Yes | Out-Null
    Write-State '+' "link $Name enabled on $Target"
  } else { Write-State '=' "link $Name -> $Target" }
}

Write-Host "18-Set-AuditAndTier0.ps1 version 2026-12-12.1 | domain $dom"

# ---------------------------------------------------------------- D-085
Write-Host '--- D-085: OU=Domain Controllers protection'
$dcou = "OU=Domain Controllers,$dn"
if ((Get-ADOrganizationalUnit -Identity $dcou -Properties ProtectedFromAccidentalDeletion).ProtectedFromAccidentalDeletion) {
  Write-State '=' 'OU=Domain Controllers protected'
} else {
  Set-ADOrganizationalUnit -Identity $dcou -ProtectedFromAccidentalDeletion $true
  Write-State '+' 'OU=Domain Controllers protected'
}

# ---------------------------------------------------------------- D-086
Write-Host '--- D-086: SACL on OU=PAKNAOO'
$path     = "AD:OU=PAKNAOO,$dn"
$everyone = [Security.Principal.SecurityIdentifier]'S-1-1-0'
$rights   = [System.DirectoryServices.ActiveDirectoryRights]'CreateChild, DeleteChild, Delete, DeleteTree, WriteProperty'
$inhAll   = [System.DirectoryServices.ActiveDirectorySecurityInheritance]::All
$acl      = Get-Acl -Path $path -Audit
$hasSacl  = $acl.GetAuditRules($true, $false, [Security.Principal.SecurityIdentifier]) | Where-Object {
  $_.IdentityReference -eq $everyone -and $_.ActiveDirectoryRights -eq $rights -and $_.AuditFlags -eq 'Success' -and
  $_.InheritanceType -eq $inhAll -and $_.ObjectType -eq [guid]::Empty }
if ($hasSacl) { Write-State '=' 'SACL rule on OU=PAKNAOO' }
else {
  $acl.AddAuditRule([System.DirectoryServices.ActiveDirectoryAuditRule]::new($everyone, $rights, [System.Security.AccessControl.AuditFlags]::Success, $inhAll))
  Set-Acl -Path $path -AclObject $acl
  Write-State '+' 'SACL rule on OU=PAKNAOO'
}

# ---------------------------------------------------------------- D-087
Write-Host '--- D-087: Audit File Share on FS01 only'
$srvOU = "OU=Servers,OU=Computers,OU=PAKNAOO,$dn"
$g87 = Get-OrNewGpo -Name 'GPO-SRV-FS01-Audit-FileShare' -Comment 'D-087: Audit File Share (5140/5142/5143/5144) on FS01 only'
Set-GpoMachineFile -Gpo $g87 -RelPath 'Machine\Microsoft\Windows NT\Audit\audit.csv' -Encoding ASCII `
  -ExtensionNames '[{F3CCC681-B74C-4060-9F26-CD84525DCA2A}{0F3F3735-573D-9804-99E4-AB2A69BA5FD4}]' -Lines @(
    'Machine Name,Policy Target,Subcategory,Subcategory GUID,Inclusion Setting,Exclusion Setting,Setting Value'
    ',System,Audit File Share,{0cce9224-69ae-11d9-bed3-505054503030},Success and Failure,,3'
  )
$perm = Get-GPPermission -Guid $g87.Id -All
if (($perm | Where-Object { $_.Trustee.Name -eq 'FS01$' }).Permission -ne 'GpoApply') {
  Set-GPPermission -Guid $g87.Id -TargetName 'FS01' -TargetType Computer -PermissionLevel GpoApply | Out-Null
  Write-State '+' 'GPO-SRV-FS01-Audit-FileShare: FS01$ GpoApply'
} else { Write-State '=' 'GPO-SRV-FS01-Audit-FileShare: FS01$ GpoApply' }
if (($perm | Where-Object { $_.Trustee.Name -eq 'Authenticated Users' }).Permission -ne 'GpoRead') {
  Set-GPPermission -Guid $g87.Id -TargetName 'Authenticated Users' -TargetType Group -PermissionLevel GpoRead -Replace | Out-Null
  Write-State '+' 'GPO-SRV-FS01-Audit-FileShare: Authenticated Users GpoRead only'
} else { Write-State '=' 'GPO-SRV-FS01-Audit-FileShare: Authenticated Users GpoRead only' }
Set-Link -Name 'GPO-SRV-FS01-Audit-FileShare' -Target $srvOU

# ---------------------------------------------------------------- D-088
Write-Host '--- D-088: deny local and RDP logon for svc-backup'
$svcSid = (Get-ADUser -Identity 'svc-backup').SID.Value
$g88 = Get-OrNewGpo -Name 'GPO-CMP-SvcBackup-Deny-Logon' -Comment 'D-088: deny local and RDP logon for svc-backup; batch logon unchanged'
Set-GpoMachineFile -Gpo $g88 -RelPath 'Machine\Microsoft\Windows NT\SecEdit\GptTmpl.inf' -Encoding Unicode `
  -ExtensionNames '[{827D319E-6EAC-11D2-A4EA-00C04F79F83A}{803E14A0-B4FB-11D0-A0D0-00A0C90F574B}]' -Lines @(
    '[Unicode]'
    'Unicode=yes'
    '[Version]'
    'signature="$CHICAGO$"'
    'Revision=1'
    '[Privilege Rights]'
    "SeDenyInteractiveLogonRight = *$svcSid"
    "SeDenyRemoteInteractiveLogonRight = *$svcSid"
  )
Set-Link -Name 'GPO-CMP-SvcBackup-Deny-Logon' -Target $dn

# ---------------------------------------------------------------- D-089
Write-Host '--- D-089: BK01 as Tier 0'
$t0grp = 'GG_T0_ADMINS'
if (Get-ADGroup -Filter "Name -eq '$t0grp'") { Write-State '=' "group $t0grp exists" }
else {
  New-ADGroup -Name $t0grp -GroupScope Global -GroupCategory Security -Path "OU=Security,OU=Groups,OU=PAKNAOO,$dn" `
    -Description 'D-089: Tier 0 LAPS decryptor for BK01. Kept empty; add an account only for the duration of a password read.'
  Write-State '+' "group $t0grp created"
}
$t0sid = (Get-ADGroup -Identity $t0grp).SID
if ((Get-ADGroupMember -Identity $t0grp | Measure-Object).Count -gt 0) { Write-State '!' "$t0grp is not empty" }
else { Write-State '=' "$t0grp is empty" }

$t0ou = "OU=Tier0Servers,OU=Computers,OU=PAKNAOO,$dn"
if (Get-ADOrganizationalUnit -Filter "Name -eq 'Tier0Servers'" -SearchBase "OU=Computers,OU=PAKNAOO,$dn") { Write-State '=' 'OU Tier0Servers exists' }
else {
  New-ADOrganizationalUnit -Name 'Tier0Servers' -Path "OU=Computers,OU=PAKNAOO,$dn" -ProtectedFromAccidentalDeletion $true -Description 'D-089: Tier 0 servers (BK01)'
  Write-State '+' 'OU Tier0Servers created'
}

$compGuid  = Get-SchemaGuid 'computer'
$pwdGuid   = Get-SchemaGuid 'msLAPS-Password'
$encGuid   = Get-SchemaGuid 'msLAPS-EncryptedPassword'
$ownerRts  = [Security.Principal.SecurityIdentifier]'S-1-3-4'
$selfSid   = [Security.Principal.SecurityIdentifier]'S-1-5-10'
$WP        = [System.DirectoryServices.ActiveDirectoryRights]::WriteProperty
$RP        = [System.DirectoryServices.ActiveDirectoryRights]::ReadProperty

$acl   = Get-Acl -Path "AD:$t0ou"
$rules = $acl.GetAccessRules($true, $false, [Security.Principal.SecurityIdentifier])
if ($rules | Where-Object { $_.IdentityReference -eq $ownerRts -and $_.ActiveDirectoryRights -eq 'ReadControl' -and $_.InheritedObjectType -eq $compGuid }) {
  Write-State '=' 'Tier0Servers: OWNER RIGHTS ReadControl'
} else {
  $acl.AddAccessRule([System.DirectoryServices.ActiveDirectoryAccessRule]::new($ownerRts, [System.DirectoryServices.ActiveDirectoryRights]::ReadControl,
    [System.Security.AccessControl.AccessControlType]::Allow, [System.DirectoryServices.ActiveDirectorySecurityInheritance]::Descendents, $compGuid))
  Set-Acl -Path "AD:$t0ou" -AclObject $acl
  Write-State '+' 'Tier0Servers: OWNER RIGHTS ReadControl'
}
if ($rules | Where-Object { $_.IdentityReference -eq $selfSid -and $_.ObjectType -eq $pwdGuid -and $_.ActiveDirectoryRights.HasFlag($WP) }) {
  Write-State '=' 'Tier0Servers: LAPS computer self permission'
} else {
  Set-LapsADComputerSelfPermission -Identity $t0ou | Out-Null
  Write-State '+' 'Tier0Servers: LAPS computer self permission'
}
if ($rules | Where-Object { $_.IdentityReference -eq $t0sid -and $_.ObjectType -eq $encGuid -and $_.ActiveDirectoryRights.HasFlag($RP) }) {
  Write-State '=' "Tier0Servers: LAPS read permission for $t0grp"
} else {
  Set-LapsADReadPasswordPermission -Identity $t0ou -AllowedPrincipals "$nb\$t0grp" | Out-Null
  Write-State '+' "Tier0Servers: LAPS read permission for $t0grp"
}

$g89 = Get-OrNewGpo -Name 'GPO-T0-LAPS' -Comment 'D-089: Windows LAPS for Tier 0 servers; decryptor GG_T0_ADMINS (kept empty)'
$lk = 'HKLM\Software\Microsoft\Windows\CurrentVersion\Policies\LAPS'
$have = @{}
try { Get-GPRegistryValue -Guid $g89.Id -Key $lk | ForEach-Object { $have[$_.ValueName] = "$($_.Value)" } } catch { }
$want = [ordered]@{ BackupDirectory = 2; PasswordAgeDays = 30; PasswordLength = 20; PasswordComplexity = 4; ADPasswordEncryptionEnabled = 1; ADEncryptedPasswordHistorySize = 6 }
foreach ($k in $want.Keys) {
  if ($have[$k] -eq "$($want[$k])") { Write-State '=' "GPO-T0-LAPS: $k = $($want[$k])" }
  else {
    Set-GPRegistryValue -Guid $g89.Id -Key $lk -ValueName $k -Type DWord -Value $want[$k] | Out-Null
    Write-State '+' "GPO-T0-LAPS: $k = $($want[$k])"
  }
}
if ($have['ADPasswordEncryptionPrincipal'] -eq $t0sid.Value) { Write-State '=' "GPO-T0-LAPS: ADPasswordEncryptionPrincipal = $t0grp" }
else {
  Set-GPRegistryValue -Guid $g89.Id -Key $lk -ValueName 'ADPasswordEncryptionPrincipal' -Type String -Value $t0sid.Value | Out-Null
  Write-State '+' "GPO-T0-LAPS: ADPasswordEncryptionPrincipal = $t0grp"
}
foreach ($ln in 'GPO-SRV-WinRM-Restriction', 'GPO-CMP-Inactivity-Lock', 'GPO-T0-LAPS') { Set-Link -Name $ln -Target $t0ou }

$bkdn = (Get-ADComputer -Identity 'BK01').DistinguishedName
if ($bkdn -like "*,$t0ou") { Write-State '=' 'BK01 in Tier0Servers' }
else {
  Move-ADObject -Identity $bkdn -TargetPath $t0ou
  $bkdn = (Get-ADComputer -Identity 'BK01').DistinguishedName
  Write-State '+' 'BK01 moved to Tier0Servers'
  Write-State '!' 'BK01 moved now: run Reset-LapsPassword on BK01 and check AuthorizedDecryptor = GG_T0_ADMINS'
}
$acl = Get-Acl -Path "AD:$bkdn"
if ($acl.Owner -eq "$nb\Domain Admins") { Write-State '=' 'BK01 owner Domain Admins' }
else {
  $acl.SetOwner([Security.Principal.NTAccount]"$nb\Domain Admins")
  Set-Acl -Path "AD:$bkdn" -AclObject $acl
  Write-State '+' 'BK01 owner Domain Admins'
}

# ---------------------------------------------------------------- D-090
Write-Host '--- D-090: AD Recycle Bin'
$rb = Get-ADOptionalFeature -Filter "Name -eq 'Recycle Bin Feature'"
if (($rb.EnabledScopes | Measure-Object).Count -gt 0) { Write-State '=' 'AD Recycle Bin enabled' }
elseif ($EnableRecycleBin) {
  Enable-ADOptionalFeature -Identity $rb.DistinguishedName -Scope ForestOrConfigurationSet -Target (Get-ADForest).Name
  Write-State '+' 'AD Recycle Bin enable requested'
} else { Write-State '!' 'AD Recycle Bin not enabled (run with -EnableRecycleBin; irreversible)' }

Write-Host ('Done. Attention items: {0}' -f $script:Attention)