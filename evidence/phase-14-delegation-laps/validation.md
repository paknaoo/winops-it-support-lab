# Phase 14 — Delegation, Windows LAPS and closing earlier gaps: validation

**Dates:** 2026-11-25 (incident only), 2026-12-01, 2026-12-02 · **Validated from:** WKS-001 as `PAKNAOO\Administrator`, and in `runas` sessions as `adm-ewan.campbell` (help desk) and `adm-sophie.clarke` (systems administration) · **Scripts:** [`14-Set-ADDelegation.ps1`](../../scripts/14-Set-ADDelegation.ps1), [`14-New-LapsGpos.ps1`](../../scripts/14-New-LapsGpos.ps1)

## Checks

### DHCP after a DC01 restart (D-058, [INC012](../../incidents/INC012-dhcp-server-not-authorised-at-boot.md))

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | Start type | `sc.exe qc DHCPServer` on DC01 — [screenshot](../../incidents/screenshots/INC012_dc01_delayed_auto.png) | `AUTO_START (DELAYED)` | PASS |
| 2 | Authorisation at start, 2026-12-01 | DC01 System log after the restart — [screenshot](../../incidents/screenshots/INC012_dc01_events_after_fix.png) | DHCP Server starts after AD DS; 1044, no 1046 | PASS — boot 10:10:25, DHCP Server 10:12:57 (+2 min 32 s), 1044 |
| 3 | Lease without manual action, 2026-12-01 | `ipconfig /all` on WKS-001 — [screenshot](../../incidents/screenshots/INC012_wks001_lease_after_fix.png) | Lease from DC01 on the client's own retry | PASS — APIPA at 10:15:17, lease obtained 10:15:24 |
| 4 | Normal lab start, 2026-12-02 | DC01 System log; `ipconfig /all` and boot time on WKS-001 | 1044 at start; WKS-001 leases at boot | PASS — DC01 boot 09:55:40, DHCP Server 09:58:10 (+2 min 30 s), 1044; WKS-001 boot 10:00:22, lease 10:00:30 |

### Delegation (D-059 – D-061)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 5 | State before | Quota, `adm-` memberships, `GG_IT*` groups, explicit ACEs on the target OUs | Baseline recorded | PASS — quota 10; four `adm-` accounts in no group; `GG_IT_HELPDESK` empty; no `GG_IT_*` entries on the OUs |
| 6 | Delegation script | `14-Set-ADDelegation.ps1`, run twice | First run creates; second run all `[=]` | PASS |
| 7 | Role groups | `Get-ADGroupMember` | Help desk: Ewan, Nadia, `GG_IT_SYSADMINS`; sysadmins: Sophie, Jamie | PASS |
| 8 | Delegated entries | `dsacls` on the OUs and groups; `Get-Acl` on `GG_FINANCE` | Entries as designed; none on `GG_IT_SYSADMINS` or `DL_FS_Finance_RW` | PASS — see note |
| 9 | Quota and Account Operators | `ms-DS-MachineAccountQuota`; `Get-ADGroupMember 'Account Operators'` | 0; no members | PASS |
| 10 | Help desk: allowed actions | As `adm-ewan.campbell`: unlock, reset password, force change, add and remove a member of `GG_FINANCE`, create and delete a computer in Workstations | All succeed | PASS |
| 11 | Help desk: refused actions | Force change and unlock on `adm-sophie.clarke`; add self to `GG_IT_SYSADMINS`; add a user to `GG_IT_HELPDESK` and `DL_FS_Finance_RW`; change `Title` | `Insufficient access rights` | PASS (6 of 6) |
| 12 | Help desk: computer in Servers | `New-ADComputer -Path <Servers>` as help desk | Refused, nothing created | PASS — message *A required attribute is missing*, not an access error (LL-078); no `TEST-HD*` object afterwards |
| 13 | Clean-up | `Get-ADComputer TEST-HD*`, `GG_FINANCE` members, Liam's lockout and `Title` | No test objects; 4 members; unlocked; `Title` unchanged | PASS |
| 14 | Audit trail | DC01 Security log: 4740, 4767, 4724, 4728, 4729, 4741, 4743 | Each help desk action recorded with `adm-ewan.campbell` as subject | PASS |

### Windows LAPS (D-062, D-063)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 15 | Pre-checks | Central Store, LAPS module, domain mode, schema search, Schema Admins, schema master | ADMX present; module present; 2016 or later; no LAPS attributes; Administrator in Schema Admins | PASS — `Windows2025Domain`; no `ms-LAPS-*` or `ms-Mcs-AdmPwd*`; schema master DC01 |
| 16 | Schema extension | `Update-LapsADSchema`; the same schema query before and after | 7 `msLAPS-*` attributes, 1 extended right, `computer` may contain them | PASS — created 2026-12-01 11:17:48 |
| 17 | AD permissions | `Set-LapsADComputerSelfPermission`, `Set-LapsAD{Read,Reset}PasswordPermission`; ACL with GUIDs resolved | Help desk on Workstations, sysadmins on Servers; no `(ALL)` object type | PASS |
| 18 | GPO script and values | `14-New-LapsGpos.ps1` run twice; `Get-GPRegistryValue`; `Get-GPInheritance` | Values as designed; links enabled | PASS |
| 19 | Policy processing | `Microsoft-Windows-LAPS/Operational` on WKS-001 and FS01 | 10015 → 10018 → 10020 → 10004 | PASS — WKS-001 11:28:27, FS01 11:29:44 |
| 20 | Domain Admin reading | `Get-LapsADPassword` as Administrator | Metadata only | PASS — `Source EncryptedPassword`, `DecryptionStatus Unauthorized`, expiry 31 Dec |
| 21 | Help desk reading | As `adm-ewan.campbell` — [screenshot](screenshots/phase14_laps_helpdesk_visibility.png) | WKS-001 decrypts; FS01 nothing | PASS — WKS-001 `Success` (`wksadmin`); FS01 no output and no error (LL-075) |
| 22 | Sysadmin reading | As `adm-sophie.clarke` | Both decrypt | PASS — `wksadmin` and `Administrator`, `Success`; token includes both role groups |
| 23 | Forced rotation | Sysadmin: `Set-LapsADPasswordExpirationTime -Identity FS01`; then policy processing on FS01 | New password, new expiry | PASS — rotated 11:48:58, reason `0x1`, expiry 31 Dec 11:48:58 |

### Gaps from Phases 10–13 (D-064 – D-068)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 24 | Inactivity limit in the GPO | XML report before linking — [GPMC](screenshots/phase14_c1_inactivity_setting.png) | `InactivityTimeoutSecs` 900 | PASS |
| 25 | Inactivity limit applied | Registry on WKS-001, FS01, DC01 | 900 on each | PASS |
| 26 | Inactivity limit works | DC01 console left idle — [screenshot](screenshots/phase14_c1_dc01_locked.png) | Locked after 15 minutes | PASS |
| 27 | Execution policy | `Get-ExecutionPolicy -List` on WKS-001 | `MachinePolicy RemoteSigned` | PASS |
| 28 | RemoteSigned enforced | Script with `Zone.Identifier ZoneId=3`; then `Unblock-File` | Blocked; runs after unblocking | PASS — see note |
| 29 | NetBIOS on USERS | DHCP vendor option 001 = 2; `ipconfig /renew` on WKS-001 | `NetBIOS over Tcpip: Disabled` | PASS (was `Enabled`) |
| 30 | NetBIOS on the servers | `SetTcpipNetbios 2` on DC01 and FS01 | `TcpipNetbiosOptions = 2` | PASS (was 0) |
| 31 | AD without NetBIOS | `nltest /dsgetdc`, `nltest /sc_query`, FS01 secure channel, `Test-Path \\FS01\Company`, `Resolve-DnsName FS01`, `gpupdate` | All work | PASS |
| 32 | NetBIOS gone from the firewall log | FW01 filter log, UDP 137/138 | No entries after the change | PASS — as reported, see note |
| 33 | Inbound 135 and 7680 blocked | `Get-NetFirewallRule -PolicyStore ActiveStore -Name WKS-Block-*` | 3 rules, Block, source GroupPolicy | PASS |
| 34 | Delivery Optimization | `DODownloadMode`; listening ports after restarting DoSvc | 0; nothing on 7680 | PASS — 135 still listens (RPC), blocked inbound |
| 35 | Share folder ACL | `icacls D:\` and the share folders; test folder `D:\AclTest`; removal from 8 folders | Cause reproduced; no explicit Administrators entry; inherited entry remains; shares reachable | PASS |

**Note on check 8:** `dsacls` names the delegated write of `member` on the department groups *Add/Remove self as member*. `Get-Acl` shows the object type `bf9679c0-0de6-11d0-a285-00aa003049e2`, the `member` attribute, with `ReadProperty, WriteProperty`, and check 10 proves that the help desk can add another user. In the same way, the validated write to the DNS host name appears as *DNS Host Name Attributes* (LL-072).

**Note on checks 10–14:** Liam's account was locked beforehand with six wrong passwords from the administrator's session, so that the help desk had something to unlock. After the tests his password is one the help desk set and he must change it at the next logon; this is the state of a real reset, left as it is.

**Note on check 20:** the Domain Admin can read the encrypted attribute but cannot decrypt it. This is accountability rather than a boundary: a Domain Admin can add itself to the decryptor group, and that membership change is logged (D-063).

**Note on check 23:** the expiry was set by the sysadmin at 11:48:36. The rotation then ran when policy processing was started on FS01 from the administrator's session (event 10053, *Administrator request*), with reason `0x1`. Without that, FS01 would have rotated at its next background processing.

**Note on check 28:** the first test used a file copied through the VMware Shared Folder. It had no `Zone.Identifier`, so RemoteSigned treated it as local and ran it — that file was `14-New-LapsGpos.ps1`, and its run (all `[=]`) changed nothing. The test was repeated with a mark of the web added by hand (LL-076). Because machine policy has the highest precedence, the process-scoped Bypass used in Phases 12 and 14 (D-048) no longer overrides it; that follows from the precedence order and was not tested separately.

**Note on check 31:** the `gpupdate` run straight after the NetBIOS change printed no output. Computer policy was later refreshed successfully in the same session, after the firewall rules were added (check 33).

**Note on check 32:** the builder searched the FW01 filter log for UDP 137/138: 60 entries between 10:00 and 10:27, then one at 10:28:03 from DC01 (`vmx4`) during the change, and none after it. The search output was not kept as a file.

## Evidence not captured

- `phase14_inc_wks001_renew_liveview.png` (incident, 2026-11-25) was not provided; the relay and filter logs cover the same traffic.
- Liam's lockout preparation, the `runas` sessions and the INC001 investigation are in the administrator's transcript, kept in `evidence-raw/` only. The help desk and sysadmin sessions have their own transcripts; their output is quoted below.
- No LAPS password was displayed at any point: `-AsPlainText` was not used.

## Output

Delegation script, first run (WKS-001, prompts shortened):

```text
PS> C:\Scripts\14-Set-ADDelegation.ps1
[+] GRP  GG_IT_SYSADMINS
[+] MEM  GG_IT_SYSADMINS in GG_IT_HELPDESK
[+] MEM  adm-ewan.campbell in GG_IT_HELPDESK
[+] MEM  adm-nadia.kowalski in GG_IT_HELPDESK
[+] MEM  adm-sophie.clarke in GG_IT_SYSADMINS
[+] MEM  adm-jamie.robertson in GG_IT_SYSADMINS
[+] ACE  GG_IT_HELPDESK on OU=Users,… (CA;Reset Password;user | RPWP;lockoutTime;user | RPWP;pwdLastSet;user)
[+] ACE  GG_IT_HELPDESK on CN=GG_MANAGEMENT,… (RPWP;member)
…  (GG_FINANCE, GG_SALES, GG_OPERATIONS, GG_HR, GG_IT)
[+] ACE  GG_IT_HELPDESK on OU=Workstations,… (CCDC;computer | CA;Reset Password;computer | RPWP;Account Restrictions;computer | WS;Validated write to DNS host name;computer | WS;Validated write to service principal name;computer)
[+] ACE  GG_IT_SYSADMINS on OU=Servers,… (same set)
[+] MAQ  ms-DS-MachineAccountQuota 10 -> 0
Done.

PS> foreach ($o in $check) { "== $o"; dsacls $o | Select-String 'GG_IT_' -Context 1,0 }
== CN=GG_FINANCE,…
> Allow PAKNAOO\GG_IT_HELPDESK          SPECIAL ACCESS for Add/Remove self as member
== CN=GG_IT_SYSADMINS,…
== CN=DL_FS_Finance_RW,…

PS> (Get-Acl "AD:$((Get-ADGroup GG_FINANCE).DistinguishedName)").Access | Where-Object { $_.IdentityReference -like '*GG_IT_HELPDESK' } | …
ReadProperty, WriteProperty bf9679c0-0de6-11d0-a285-00aa003049e2       False
```

Help desk session (`adm-ewan.campbell`, from its own transcript):

```text
PS> whoami /groups | Select-String 'GG_IT'
PAKNAOO\GG_IT_HELPDESK    Group    S-1-5-21-3889858780-2620701623-3465947294-1109
PS> Unlock-ADAccount liam.murray
PS> Set-ADAccountPassword liam.murray -Reset -NewPassword (Read-Host -AsSecureString 'New password for liam.murray')
PS> Set-ADUser liam.murray -ChangePasswordAtLogon $true
PS> Add-ADGroupMember GG_FINANCE -Members liam.murray
PS> Remove-ADGroupMember GG_FINANCE -Members liam.murray -Confirm:$false
PS> New-ADComputer -Name TEST-HD01 -Path $ouWks
CN=TEST-HD01,OU=Workstations,OU=Computers,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test
PS> Remove-ADComputer TEST-HD01 -Confirm:$false
DENIED (expected): force change on adm-sophie.clarke -> Insufficient access rights to perform the operation
DENIED (expected): unlock adm-sophie.clarke -> Insufficient access rights to perform the operation
DENIED (expected): add self to GG_IT_SYSADMINS -> Insufficient access rights to perform the operation
DENIED (expected): add liam to GG_IT_HELPDESK -> Insufficient access rights to perform the operation
DENIED (expected): add liam to DL_FS_Finance_RW -> Insufficient access rights to perform the operation
DENIED (expected): change Title on liam.murray -> Insufficient access rights to perform the operation
DENIED (expected): create computer in Servers OU -> A required attribute is missing
```

Audit trail on DC01 (subject and target from the event text):

```text
TimeCreated           Id Subject           Target
01/12/2026 10:30:43 4728 Administrator     CN=GG_IT_SYSADMINS,…   (and Ewan, Nadia, Sophie, Jamie)
01/12/2026 10:41:09 4724 Administrator     adm-ewan.campbell
01/12/2026 10:41:39 4724 Administrator     adm-sophie.clarke
01/12/2026 10:45:10 4740 DC01$             liam.murray
01/12/2026 10:46:46 4767 adm-ewan.campbell liam.murray
01/12/2026 10:48:33 4724 adm-ewan.campbell liam.murray
01/12/2026 10:48:34 4728 adm-ewan.campbell CN=Liam
01/12/2026 10:48:34 4729 adm-ewan.campbell CN=Liam
01/12/2026 10:48:34 4741 adm-ewan.campbell TEST-HD01$
01/12/2026 10:48:34 4724 adm-ewan.campbell TEST-HD01$
01/12/2026 10:48:34 4743 adm-ewan.campbell TEST-HD01$
```

LAPS schema and permissions:

```text
PS> Get-ADObject -SearchBase $schema -Filter "Name -like 'ms-LAPS-*'" …           # before: no output
PS> Update-LapsADSchema -Verbose -Confirm:$false
VERBOSE: Successfully added new schema attribute: 'CN=ms-LAPS-Password,…'
…  (6 more attributes)
VERBOSE: Successfully added new extended right: 'CN=ms-LAPS-Encrypted-Password-Attributes,CN=Extended-Rights,…'
VERBOSE: The 'computer' classSchema is missing 7 out of 7 LAPS mayContains
VERBOSE: Successfully modified mayContain on: 'CN=computer,…'
PS> Get-ADObject -SearchBase $schema -Filter "Name -like 'ms-LAPS-*'" …           # after
msLAPS-CurrentPasswordVersion       01/12/2026 11:17:48
msLAPS-EncryptedDSRMPassword        01/12/2026 11:17:48
msLAPS-EncryptedDSRMPasswordHistory 01/12/2026 11:17:48
msLAPS-EncryptedPassword            01/12/2026 11:17:48
msLAPS-EncryptedPasswordHistory     01/12/2026 11:17:48
msLAPS-Password                     01/12/2026 11:17:48
msLAPS-PasswordExpirationTime       01/12/2026 11:17:48

== OU=Workstations,OU=Computers,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test
IdentityReference      ActiveDirectoryRights       Object                          AppliesTo
PAKNAOO\GG_IT_HELPDESK ReadProperty, ExtendedRight msLAPS-EncryptedPasswordHistory computer
PAKNAOO\GG_IT_HELPDESK ReadProperty, ExtendedRight msLAPS-EncryptedPassword        computer
PAKNAOO\GG_IT_HELPDESK ReadProperty, WriteProperty msLAPS-PasswordExpirationTime   computer
PAKNAOO\GG_IT_HELPDESK ReadProperty, ExtendedRight msLAPS-Password                 computer
PAKNAOO\GG_IT_HELPDESK ReadProperty                msLAPS-CurrentPasswordVersion   computer
…  (join rights from the delegation script)
== OU=Servers,…   the same set for PAKNAOO\GG_IT_SYSADMINS
```

LAPS GPOs and processing:

```text
== GPO-WKS-LAPS
BackupDirectory                 DWord   2
PasswordAgeDays                 DWord   30
PasswordLength                  DWord   20
PasswordComplexity              DWord   4
ADPasswordEncryptionEnabled     DWord   1
ADEncryptedPasswordHistorySize  DWord   6
ADPasswordEncryptionPrincipal  String   S-1-5-21-3889858780-2620701623-3465947294-1109
AdministratorAccountName       String   wksadmin
== GPO-SRV-LAPS
…  (same values, ADPasswordEncryptionPrincipal …-1155, no AdministratorAccountName)

01/12/2026 11:28:27 10015 The managed account password needs to be updated due to one or more reasons (0x7A06):
01/12/2026 11:28:27 10018 LAPS successfully updated Active Directory with the new password.
01/12/2026 11:28:27 10020 LAPS successfully updated the local admin account with the new password.
01/12/2026 11:28:27 10004 LAPS policy processing succeeded.

PS> Get-LapsADPassword -Identity WKS-001, FS01 | …                                  # as Administrator
ComputerName        : WKS-001
Source              : EncryptedPassword
DecryptionStatus    : Unauthorized
AuthorizedDecryptor : PAKNAOO\GG_IT_HELPDESK
ExpirationTimestamp : 31/12/2026 11:28:26
ComputerName        : FS01
Source              : EncryptedPassword
DecryptionStatus    : Unauthorized
AuthorizedDecryptor : PAKNAOO\GG_IT_SYSADMINS
ExpirationTimestamp : 31/12/2026 11:29:44
```

Role tests (from the help desk and sysadmin transcripts):

```text
# adm-ewan.campbell
ComputerName        : WKS-001
Account             : wksadmin
Source              : EncryptedPassword
DecryptionStatus    : Success
AuthorizedDecryptor : PAKNAOO\GG_IT_HELPDESK
                                                    # FS01: no output, no error

# adm-sophie.clarke
PAKNAOO\GG_IT_HELPDESK    Group    S-1-5-21-…-1109
PAKNAOO\GG_IT_SYSADMINS   Group    S-1-5-21-…-1155
ComputerName : WKS-001   Account : wksadmin        DecryptionStatus : Success
ComputerName : FS01      Account : Administrator   DecryptionStatus : Success
PS> Set-LapsADPasswordExpirationTime -Identity FS01
CN=FS01,OU=Servers,OU=Computers,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test PasswordReset

# FS01, after policy processing
01/12/2026 11:48:58 10053 LAPS is processing the current policy in response to an Administrator request.
01/12/2026 11:48:58 10015 The managed account password needs to be updated due to one or more reasons (0x1):
01/12/2026 11:48:58 10018 LAPS successfully updated Active Directory with the new password.
01/12/2026 11:48:58 10020 LAPS successfully updated the local admin account with the new password.
PS> Get-LapsADPassword -Identity FS01 | Select-Object ComputerName, PasswordUpdateTime, ExpirationTimestamp
FS01         01/12/2026 11:48:58 31/12/2026 11:48:58
```

Inactivity limit and execution policy (2026-12-02):

```text
PS> $r.OuterXml … | Select-String 'InactivityTimeoutSecs'
<q1:KeyName>MACHINE\Software\Microsoft\Windows\CurrentVersion\Policies\System\InactivityTimeoutSecs</q1:KeyName><q1:SettingNumber>900</q1:SettingNumber> …
PS> foreach ($t in $ouWks, $ouSrv, $ouDC) { New-GPLink -Name 'GPO-CMP-Inactivity-Lock' -Target $t -LinkEnabled Yes }
PS> (Get-ItemProperty HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\System).InactivityTimeoutSecs
900                                                   # WKS-001; FS01 and DC01 also 900

PS> Get-ExecutionPolicy -List
MachinePolicy    RemoteSigned
PS> Set-Content C:\Scripts\ep-test.ps1 -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3"
PS> try { & C:\Scripts\ep-test.ps1 } catch { "BLOCKED: $($_.Exception.Message)" }
BLOCKED: File C:\Scripts\ep-test.ps1 cannot be loaded. The file C:\Scripts\ep-test.ps1 is not digitally signed. …
PS> Unblock-File C:\Scripts\ep-test.ps1
PS> & C:\Scripts\ep-test.ps1
ep-test ran
```

NetBIOS (2026-12-02):

```text
PS> ipconfig /all | Select-String 'NetBIOS'
   NetBIOS over Tcpip. . . . . . . . : Enabled
PS> Invoke-Command -ComputerName DC01 { Set-DhcpServerv4OptionValue -ScopeId 10.20.10.0 -VendorClass 'Microsoft Windows 2000 Options' -OptionId 1 -Value 2; … }
OptionId : 1
Name     : Microsoft Disable Netbios Option
Value    : {2}
PS> ipconfig /renew | Out-Null; ipconfig /all | Select-String 'IPv4|NetBIOS'
   IPv4 Address. . . . . . . . . . . : 10.20.10.100(Preferred)
   NetBIOS over Tcpip. . . . . . . . : Disabled
FS01  TcpipNetbiosOptions = 2
DC01  TcpipNetbiosOptions = 2
PS> nltest /dsgetdc:ad.paknaoo.test | Select-String 'DC:|Flags'
           DC: \\DC01.ad.paknaoo.test
PS> nltest /sc_query:ad.paknaoo.test | Select-String 'Trusted DC|Status'
Trusted DC Connection Status Status = 0 0x0 NERR_Success
PS> Test-Path \\FS01\Company
True
```

Ports 135 and 7680, and the share ACL fix:

```text
PS> Get-NetFirewallRule -PolicyStore ActiveStore -Name 'WKS-Block-*' | Select-Object Name, Enabled, Action, Direction, PolicyStoreSourceType
WKS-Block-RPC-EPM-In  True  Block  Inbound  GroupPolicy
WKS-Block-DO-TCP-In   True  Block  Inbound  GroupPolicy
WKS-Block-DO-UDP-In   True  Block  Inbound  GroupPolicy
PS> Get-NetTCPConnection -State Listen -LocalPort 135, 7680 -ErrorAction SilentlyContinue | …
::                 135           448
0.0.0.0            135           448

PS> Invoke-Command -ComputerName FS01 { icacls D:\ … }
D:\ BUILTIN\Administrators:(OI)(CI)(F)
    NT AUTHORITY\SYSTEM:(OI)(CI)(F)
    CREATOR OWNER:(OI)(CI)(IO)(F)
    …
--- 1. after New-Item (parent inherits from D:\)
D:\AclTest\Child BUILTIN\Administrators:(F)
                 BUILTIN\Administrators:(I)(OI)(CI)(F)
                 CREATOR OWNER:(I)(OI)(CI)(IO)(F)  …
--- 2. after protecting the parent's ACL (as the share script does)
D:\AclTest\Child BUILTIN\Administrators:(F)
                 NT AUTHORITY\SYSTEM:(I)(OI)(CI)(F)
                 BUILTIN\Administrators:(I)(OI)(CI)(F)

PS> Invoke-Command -ComputerName FS01 { … icacls $p /remove:g 'BUILTIN\Administrators' … }
D:\Shares\Company                   explicit Admin: False   inherited Admin: True
D:\Shares\Departments               explicit Admin: False   inherited Admin: True
…  (six department folders, the same)
PS> Test-Path \\FS01\Company, \\FS01\Departments
True
True
```
