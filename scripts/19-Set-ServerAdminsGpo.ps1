<#
.SYNOPSIS
  D-093: make GG_IT_SYSADMINS a member of BUILTIN\Administrators on member servers in OU Servers.
.DESCRIPTION
  Creates (or checks) GPO-SRV-Sysadmins-LocalAdmin with a Restricted Groups "Member of" entry
  (GptTmpl.inf, [Group Membership], only the __Memberof line, so nothing is ever removed from
  the local Administrators group), keeps the AD versionNumber and GPT.INI Version equal,
  disables the user part of the GPO and links it to OU Servers as the last step.
  The link is refused if Tier0Servers would inherit it from OU Servers.
  Idempotent: [=] already compliant, [+] changed, [!] needs attention (nothing changed).
  Run on WKS-001 as a Domain Admin in an elevated window. The script holds no secrets.
  Rollback: Remove-GPLink, then Remove-LocalGroupMember on each server
  (Restricted Groups membership stays on the server after the GPO stops applying).
.NOTES
  Version 2026-12-18.1 (phase 19, INC010)
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$ScriptVersion = '2026-12-18.1'
$GpoName    = 'GPO-SRV-Sysadmins-LocalAdmin'
$GroupName  = 'GG_IT_SYSADMINS'
$GpoDesc    = 'D-093: GG_IT_SYSADMINS in BUILTIN\Administrators on member servers (OU Servers only, not Tier 0, not DCs)'
$SecEditCse = '[{827D319E-6EAC-11D2-A4EA-00C04F79F83A}{803E14A0-B4FB-11D0-A0D0-00A0C90F574B}]'
$AdminsSid  = 'S-1-5-32-544'

Import-Module ActiveDirectory, GroupPolicy

$script:Changes = 0
function Write-State {
    param(
        [ValidateSet('=', '+', '!')][string]$Mark,
        [string]$Text
    )
    if ($Mark -eq '+') { $script:Changes++ }
    Write-Host ('[{0}] {1}' -f $Mark, $Text)
}

Write-Host ('19-Set-ServerAdminsGpo.ps1 version {0} on {1} as {2}' -f $ScriptVersion, (hostname), (whoami))

$dom       = Get-ADDomain
$domDns    = $dom.DNSRoot
$domDn     = $dom.DistinguishedName
$ouServers = "OU=Servers,OU=Computers,OU=PAKNAOO,$domDn"

$null     = Get-ADOrganizationalUnit -Identity $ouServers
$groupSid = (Get-ADGroup -Identity $GroupName).SID.Value
$tier0Dns = @(Get-ADOrganizationalUnit -Filter "Name -eq 'Tier0Servers'" | ForEach-Object { $_.DistinguishedName })
$guardDns = @($dom.DomainControllersContainer) + $tier0Dns

# 1. GPO object
$gpo = Get-GPO -All | Where-Object DisplayName -eq $GpoName
if (-not $gpo) {
    $gpo = New-GPO -Name $GpoName -Comment $GpoDesc
    Write-State '+' "GPO created: $GpoName"
} else {
    Write-State '=' "GPO exists: $GpoName"
}

# 2. Description
if ($gpo.Description -ne $GpoDesc) {
    $gpo.Description = $GpoDesc
    Write-State '+' 'Description set'
} else {
    Write-State '=' 'Description'
}

# 3. User part disabled (computer-only GPO)
if ($gpo.GpoStatus -ne [Microsoft.GroupPolicy.GpoStatus]::UserSettingsDisabled) {
    $gpo.GpoStatus = [Microsoft.GroupPolicy.GpoStatus]::UserSettingsDisabled
    Write-State '+' 'GpoStatus set to UserSettingsDisabled'
} else {
    Write-State '=' 'GpoStatus UserSettingsDisabled'
}

# 4. GptTmpl.inf (Unicode), Restricted Groups "Member of" only
$gpoRoot = "\\$domDns\SYSVOL\$domDns\Policies\{$($gpo.Id)}"
$secDir  = Join-Path $gpoRoot 'Machine\Microsoft\Windows NT\SecEdit'
$infPath = Join-Path $secDir 'GptTmpl.inf'
$desired = @(
    '[Unicode]'
    'Unicode=yes'
    '[Version]'
    'signature="$CHICAGO$"'
    'Revision=1'
    '[Group Membership]'
    ('*{0}__Memberof = *{1}' -f $groupSid, $AdminsSid)
) -join "`r`n"

$bump = $false
$current = $null
if (Test-Path $infPath) { $current = (Get-Content -Path $infPath -Encoding Unicode -Raw).Trim() }
if ($current -ceq $desired) {
    Write-State '=' "GptTmpl.inf: $GroupName __Memberof BUILTIN\Administrators"
} else {
    if (-not (Test-Path $secDir)) { New-Item -ItemType Directory -Path $secDir -Force | Out-Null }
    Set-Content -Path $infPath -Value $desired -Encoding Unicode
    $bump = $true
    Write-State '+' "GptTmpl.inf written: $GroupName __Memberof BUILTIN\Administrators"
}

# 5. Security CSE registered on the machine side
$gpoAdDn = "CN={$($gpo.Id)},CN=Policies,CN=System,$domDn"
$gpoAd   = Get-ADObject -Identity $gpoAdDn -Properties versionNumber, gPCMachineExtensionNames
$ext     = "$($gpoAd.gPCMachineExtensionNames)"
if ($ext -ceq $SecEditCse) {
    Write-State '=' 'gPCMachineExtensionNames: Security CSE'
} elseif ($ext -eq '') {
    Set-ADObject -Identity $gpoAdDn -Replace @{ gPCMachineExtensionNames = $SecEditCse }
    $bump = $true
    Write-State '+' 'gPCMachineExtensionNames set: Security CSE'
} else {
    Write-State '!' "gPCMachineExtensionNames has an unexpected value, not changed: $ext"
}

# 6. Version: AD versionNumber and GPT.INI Version must stay equal
$gptIni  = Join-Path $gpoRoot 'GPT.INI'
$iniText = Get-Content -Path $gptIni -Raw
$iniVer  = 0
if ($iniText -match '(?m)^Version=(\d+)') { $iniVer = [int]$Matches[1] }
$adVer = [int](Get-ADObject -Identity $gpoAdDn -Properties versionNumber).versionNumber
if ($bump -or ($adVer -ne $iniVer)) {
    $oldVer = [math]::Max($adVer, $iniVer)
    $newVer = $oldVer + 1
    Set-ADObject -Identity $gpoAdDn -Replace @{ versionNumber = $newVer }
    if ($iniText -match '(?m)^Version=\d+') {
        $iniText = $iniText -replace '(?m)^Version=\d+', "Version=$newVer"
    } else {
        $iniText = $iniText.TrimEnd() + "`r`nVersion=$newVer"
    }
    Set-Content -Path $gptIni -Value $iniText.TrimEnd() -Encoding Ascii
    Write-State '+' ('Version {0} -> {1} (AD and GPT.INI)' -f $oldVer, $newVer)
} else {
    Write-State '=' ('Version {0} (AD = GPT.INI)' -f $adVer)
}

# 7. Link to OU Servers (last step), refused if Tier 0 would inherit it
$tier0Under = @($tier0Dns | Where-Object { $_ -like "*,$ouServers" })
$link = (Get-GPInheritance -Target $ouServers).GpoLinks | Where-Object { $_.GpoId -eq $gpo.Id }
if ($tier0Under.Count -gt 0) {
    Write-State '!' "Tier0Servers is under OU Servers and would inherit the link - link not created"
} elseif (-not $link) {
    New-GPLink -Guid $gpo.Id -Target $ouServers -LinkEnabled Yes | Out-Null
    Write-State '+' "Link created: $ouServers"
} elseif (-not $link.Enabled) {
    Set-GPLink -Guid $gpo.Id -Target $ouServers -LinkEnabled Yes | Out-Null
    Write-State '+' "Link enabled: $ouServers"
} else {
    Write-State '=' "Linked and enabled: $ouServers"
}

# 8. Scope guard: never in effect on Tier 0 servers or domain controllers
foreach ($t in $guardDns) {
    $hit = (Get-GPInheritance -Target $t).InheritedGpoLinks | Where-Object { $_.GpoId -eq $gpo.Id }
    if ($hit) {
        Write-State '!' "GPO is in effect on $t - must not be (D-093), not changed"
    } else {
        Write-State '=' "Not in effect on $t"
    }
}

Write-Host ('Done. Changes: {0}' -f $script:Changes)