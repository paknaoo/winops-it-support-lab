# Phase 16 — BK01 and FS01 backup: validation

**Dates:** 2026-12-05 (session 1: FW01 rules, BK01 build), 2026-12-06 (session 2: FW01 update, domain join, delegation check, disk, account, shares), 2026-12-07 (session 3: VSS, Windows Server Backup, status marker; session 4: `@GMT` test, INC009, NetBIOS, Phase 16 script) · **Validated from:** WKS-001 as `PAKNAOO\Administrator` (elevated, servers through `Invoke-Command`) and as `adm-sophie.clarke`; BK01 console as its local Administrator before the join; FW01 web GUI · **Incident:** [INC009](../../incidents/INC009-deleted-file-recovery.md) · **Script:** [`scripts/16-New-BackupInfrastructure.ps1`](../../scripts/16-New-BackupInfrastructure.ps1)

## Checks

### FW01: BACKUP segment and exceptions (D-074)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | Alias for BK01 | Firewall → Aliases — [screenshot](screenshots/phase16_fw01_alias_h_bk01.png) | `H_BK01` = 10.20.30.10 | PASS — *BK01 backup server*, created 2026-12-05 |
| 2 | BACKUP interface rules | Firewall → Rules → BACKUP — [screenshot](screenshots/phase16_fw01_rules_backup.png) | AD TCP, AD UDP and dynamic RPC to `H_DC01`; ICMP to `N_LAB`; web outside the lab; logged block last | PASS — six rules in that order, the last `BLOCK: BACKUP default deny` |
| 3 | SERVERS exception | Firewall → Rules → SERVERS — [screenshot](screenshots/phase16_fw01_rules_servers.png) | `H_FS01` → `H_BK01` TCP 445, above the block | PASS — *FS01 to BK01: SMB backup and status marker*. First created with the wrong port (HTTPS) and corrected (as reported) |
| 4 | USERS exception | Firewall → Rules → USERS — [screenshot](screenshots/phase16_fw01_rules_users.png) | `H_WKS001` → `H_BK01` `P_ADMIN`, below the server admin rule | PASS |
| 5 | Tests from BK01 | `Test-NetConnection` on the BK01 console before the join — [screenshot](screenshots/phase16_bk01_first_checks.png) | Open: 389 to DC01, 443 to the internet. Refused: 5985 to DC01, 445 to WKS-001 | PASS — `tcp=True`, `True`, `False`, `False` |
| 6 | Refused traffic logged | Live View, `action is block` — [screenshot](screenshots/phase16_fw01_liveview_backup_block.png) | `BLOCK: BACKUP default deny` for the refused tests | PASS — 10.20.30.10 → 10.20.20.10:5985 (16:09:47, 16:09:55) and → 10.20.10.100:445 (16:10:01–16:10:16); UDP 137 broadcasts at 16:46 (NetBIOS still on, check 20) |
| 7 | FW01 update | System → Firmware — [screenshot](screenshots/phase16_fw01_firmware_after_update.png) | 26.7.10p2 | PASS — *Updated on* Sun Dec 6 14:19:26 GMT 2026 (from 26.7.7). Configuration exports before and after are kept on the host, not in the repository |

### BK01 virtual machine and time (D-069, D-075)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 8 | Virtual hardware | VM settings — [memory](screenshots/phase16_bk01_vm_settings.png), [network adapter](screenshots/phase16_bk01_network_adapter.png) | NIC on `winops-backup` with a static MAC; 60 GB system and 80 GB backup disk | PASS — `00:50:56:2B:C7:62`. The screenshots show 12.1 GB RAM, used during installation and updates; reduced to 2 GB after WKS-001 froze (LL-092, as reported) |
| 9 | Time synchronisation and NIC in the `.vmx` | Selected lines of the `.vmx` (Output) | `tools.syncTime` and seven `time.synchronize.*` lines `FALSE`; `static`, `custom`, `VMnet14` | PASS — the file itself is not copied |
| 10 | Clock before the fix | `tzutil /g`, `Get-Date`, `w32tm /query` on BK01 — [screenshot](screenshots/phase16_bk01_time_skew_before.png) | — | About eight hours ahead: `Get-Date` 2026-12-06 00:06:28, compared with 16:07:37 on 2026-12-05 after the fix (check 11). Source `Local CMOS Clock`, time zone `GMT Standard Time` at the time of the check. Cause not proven |
| 11 | Clock after the fix | `w32tm /config /manualpeerlist:10.20.20.10 /syncfromflags:manual /update`, `Restart-Service w32time`, `w32tm /stripchart` — [screenshot](screenshots/phase16_bk01_time_skew_after.png) | Offset near 0 | PASS — +0.0005 s. `w32tm /resync /force` itself reported *no time data was available*; the screenshot does not show which step set the clock |
| 12 | Time source after the join | `w32tm /query /source` on BK01, 2026-12-06 | Domain hierarchy | PASS — `DC01.ad.paknaoo.test` before `/syncfromflags:domhier` was also set explicitly (D-075, LL-091) |
| 13 | Clock at the start of session 3 | `w32tm /stripchart` from BK01 to 10.20.20.10 | Offset near 0 | PASS — about −0.07 s (as reported). `Get-Date` through `Invoke-Command` had shown BK01 7 s behind, which is not an offset measurement (LL-096) |

### Domain join and OWNER RIGHTS on OU Servers (D-061, D-070 update)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 14 | Computer object | `Get-ADComputer BK01`, event 4741 on DC01, `Resolve-DnsName` | `OU=Servers`, created by systems administration; DNS A and PTR | PASS — created 14:35:44 by `adm-sophie.clarke` (4741), `mS-DS-CreatorSID` empty (LL-085), owner `adm-sophie.clarke`, `OWNER RIGHTS` ReadControl inherited; A and PTR 10.20.30.10 |
| 15 | First OWNER RIGHTS test | `dsacls <BK01> /G 'PAKNAOO\adm-sophie.clarke:RPWP;msDS-AllowedToActOnBehalfOfOtherIdentity'` | — | Invalid test: run as `PAKNAOO\Administrator`, not as the owner. It succeeded and gave `adm-sophie.clarke` an entry on that attribute |
| 16 | Clean-up | Explicit entries for `adm-sophie.clarke` on BK01; `dsacls /R` | 0 explicit entries | PASS — nine entries listed (Output) and all removed: `/R` removes every entry of the account, including those granted when the object was created |
| 17 | OWNER RIGHTS, run as the owner | The same `dsacls` as `adm-sophie.clarke` (`runas`) — [screenshot](screenshots/phase16_owner_rights_bk01_sophie.png) | Refused | PASS — *Access is denied.* |
| 18 | Applied GPOs | `gpresult /scope computer /x` on BK01 | The server GPOs, as on FS01 | PASS — Default Domain Policy, GPO-Audit-Policy, GPO-CMP-Inactivity-Lock, GPO-SRV-LAPS, GPO-SRV-WinRM-Restriction, plus the local policy; `InactivityTimeoutSecs` 900 |
| 19 | Windows LAPS | LAPS log on BK01; `Get-LapsADPassword -Identity BK01` as `Administrator` | Password in AD, encrypted, decryptor `GG_IT_SYSADMINS`; the Domain Admin cannot decrypt | PASS — `PasswordUpdateTime` 14:36:41, `EncryptedPassword`, `Unauthorized`. A later `Invoke-LapsPolicyProcessing` did not show in the log straight away (as in Phase 14; cause unknown) |
| 20 | NetBIOS over TCP/IP | `Win32_NetworkAdapterConfiguration.TcpipNetbiosOptions` | 2 | PASS — 0 → 2 on 2026-12-06 (D-066); 2 again on 2026-12-07. On the wire: check 52 |

### BK01 disk, service account and shares (D-076, D-080)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 21 | Backup disk | `Get-Disk`; disk chosen by state and size (LL-047) | One RAW 80 GB disk | PASS — disk 1 → GPT, `E:`, NTFS, label `Backup`, 80 GB |
| 22 | `svc-backup` | `Get-ADUser svc-backup` | In `OU=Service Accounts`, enabled, password never expires, no domain groups | PASS — password entered twice and compared (LL-073), held only in the password manager. Final description as in D-080 (set later, as reported) |
| 23 | Shares | `Get-SmbShare`, `Get-SmbShareAccess` on BK01 | `Backup$`: Administrators Full, `svc-backup` Change; `Status$`: Administrators Full, `FS01$` Change; both `EncryptData` | PASS |
| 24 | SMB from FS01 | `Test-NetConnection BK01 -Port 445` on FS01 | `True` | PASS |
| 25 | NTFS after the first setup | `icacls` — [screenshot](screenshots/phase16_bk01_shares_acl_before.png) | SYSTEM F, Administrators F, one account M | FAIL — an extra explicit `BUILTIN\Administrators:(F)` on both folders, after `/inheritance:r /grant:r` |
| 26 | Cause | Test folder `E:\AclTest` — [screenshot](screenshots/phase16_bk01_acl_test.png) | — | `CREATOR OWNER:(OI)(CI)(IO)(F)` on `E:\` gives the owner an explicit `(F)` without `(I)`; `/inheritance:r` keeps it, `/grant:r` adds a second entry beside it (LL-090) |
| 27 | Fix | `icacls /remove:g 'BUILTIN\Administrators'`, then `/grant:r` — [screenshot](screenshots/phase16_bk01_shares_acl_after.png) | Three entries per folder, none inherited | PASS |

### Layer 1: Shadow Copies on FS01 `D:` (D-078)

Session 3 and 4 results are taken from the build session (see *Evidence not captured*).

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 28 | Starting state | `Get-Volume D`, `vssadmin list shadowstorage`, `vssadmin list shadows`, `Get-ScheduledTask ShadowCopyVolume*` | — | `D:` *Data* 40 GB, 39.9 GB free; `D:\Shares` 2 files; no shadow storage, no copies, no task |
| 29 | Shadow storage | `vssadmin list shadowstorage` | `D:` on `D:`, maximum 4 GB (10 %) | PASS |
| 30 | Shadow copy task | `Get-ScheduledTask ShadowCopyVolume*` | Ready; daily 19:00 and 20:00; SYSTEM | PASS — `ShadowCopyVolume{24fb4ee2-d308-441e-8b52-ce116e9b34dd}`, created by hand (Server Core has no Shadow Copies GUI); triggers stored as local time without an offset, like the WSB task |
| 31 | Old version over SMB | `phase16_vss_test.txt` written as `v1`, copy at 07:05:21, file changed to `v2`; `Get-Content \\FS01\Departments\@GMT-2026.12.07-07.05.21\Sales\phase16_vss_test.txt` | `v1 before change` | PASS at 07:11, after three *not found* results between about 07:06 and 07:08 (check 33) |
| 32 | Previous Versions | File properties on WKS-001 — [screenshot](screenshots/phase16_wks-001_previous_versions.png) | The 07:05 version listed | PASS |
| 33 | `@GMT` path without and with Previous Versions | New copy `@GMT-2026.12.07-08.49.28`; Explorer windows to FS01 closed; `[IO.File]::Exists()` every 30 s for 5 minutes; then Previous Versions opened and closed; one more check | — (test) | `False` every time from 08:49:33 to 08:54:04; `True` at 08:56:37. Same pattern as check 31 (LL-099) |

### Layer 2: Windows Server Backup to BK01 (D-079, D-080, D-081)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 34 | Feature | `Install-WindowsFeature Windows-Server-Backup` on FS01 | Installed | PASS — `Success True`, no restart, module with 51 cmdlets |
| 35 | `svc-backup` writes to `Backup$` | On FS01: `New-PSDrive -Credential`, write, read and delete by UNC path | All succeed; file owner `svc-backup` | PASS — owner `PAKNAOO\svc-backup` shows the identity used |
| 36 | `svc-backup` cannot write to `Status$` | Same test | Refused | PASS — *Access is denied* on write. The mapping itself succeeded, although `svc-backup` is not on the share ACL; which layer refused the write is not proven |
| 37 | First `Set-WBPolicy` | `Set-WBPolicy` with `svc-backup` as the target credential | — (the plan expected no FS01 rights to be needed) | FAIL — *the user credentials provided are not a member of the local Administrators or Backup Operators groups* (D-080, LL-094) |
| 38 | Local Backup Operators on FS01 | `Get-LocalGroupMember 'Backup Operators'` | `svc-backup` only | PASS |
| 39 | Backup policy | `Get-WBPolicy` | `D:` only; `\\BK01\Backup$`; `VssCopyBackup`; 21:00 | PASS — `TargetType Network`, `InheritAcl True`, `PreserveExistingBackup False`; event 99 *A scheduled backup has been configured* |
| 40 | Identity of the backup task | `\Microsoft\Windows\Backup\Microsoft-Windows-WindowsBackup` | — | Runs as `svc-backup`, not SYSTEM; action `wbadmin.exe start backup -templateId:{…} -quiet` |
| 41 | Manual backup from the remote session | `Start-WBBackup -Policy (Get-WBPolicy)` | — | FAIL — *Windows Backup cannot read the backup destination*; no event logged. Cause not proven (LL-102) |
| 42 | Start the backup task on demand | `Start-ScheduledTask` | — | Refused — *The task settings do not allow the task to start on demand*; the scheduled path was tested instead with a schedule time a few minutes ahead (LL-095) |
| 43 | First scheduled backup | Task result; events 1, 4, 14; `Get-WBSummary`; `Get-WBBackupSet`; folder on BK01 | Success; backup visible on FS01 and BK01 | PASS — started 08:04:03, finished 08:04:41 (38 s), `LastTaskResult 0`, `LastBackupResultHR 0`, one version `12/07/2026-08:04`; BK01 `E:\Backup\WindowsImageBackup\FS01\Backup 2026-12-07 080403\` with a 90,177,536-byte `.vhdx` (for about 0 MB of user data); owner of `WindowsImageBackup`: `PAKNAOO\svc-backup` |
| 44 | Retention on the network target | After a second scheduled backup (08:31): `NumberOfVersions`, `Get-WBBackupSet`, folders on BK01 | — | One version, `12/07/2026-08:31`, one folder `Backup 2026-12-07 083102`; the 08:04 folder is gone. Each backup replaces the previous one (D-081). Schedule set back to 21:00 only |

### Status marker (D-077)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 45 | `C:\Scripts` on FS01 | `icacls C:\Scripts` | Only SYSTEM and Administrators Full, nothing inherited | PASS — the script runs as SYSTEM, so anyone able to edit it would run code as SYSTEM |
| 46 | Write path | Manual run of `\paknaoo\FS01-BackupStatusMarker` at 08:23; owner of the JSON on BK01 | Result 0; owner `FS01$` | PASS — owner `PAKNAOO\FS01$`: written by the computer account, no password |
| 47 | Event trigger | Second scheduled backup (check 44) | Task runs about 30 s after event 4 | PASS — event 4 at 08:32:14, task at 08:32:46, result 0; JSON `LastSuccessfulBackupTime 2026-12-07T08:31:02+00:00` (the backup's start time), `WrittenAt 2026-12-07T08:32:47+00:00` |

### Recovery, NetBIOS, script and clean-up

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 48 | INC009 — deleted folder restored from Windows Server Backup | Before → symptom → restore → `Compare-Object` of path, hash, owner and SDDL | 4 × `==` | PASS — [INC009](../../incidents/INC009-deleted-file-recovery.md) |
| 49 | Script on the existing configuration | `.\16-New-BackupInfrastructure.ps1` | Only `[=]`, no password prompt | PASS — 26 checks, all `[=]` |
| 50 | Script corrects drift | Five deliberate changes: `Status$` `EncryptData` off; `Everyone` Read on `Backup$`; `BUILTIN\Users` R on `E:\Backup`; `svc-backup` removed from Backup Operators; a line appended to the marker script. Run, then run again | Five `[+]`, then only `[=]` | PASS |
| 51 | Test data removed | `Test-Path` on `Sales\phase16_vss_test.txt` and `Finance\INC009_Q4_Reports` | `False` | PASS |
| 52 | No NetBIOS from BK01 on the wire | Live View, source 10.20.30.10, port contains `137` — [screenshot](screenshots/phase16_fw01_liveview_bk01_no_netbios.png) | No UDP 137 since NetBIOS was disabled | PASS — last broadcast 2026-12-06 14:36:38, none since, although BK01 ran on 2026-12-07 morning and again from 08:47. The one green row is WinRM from WKS-001 with source port **58137** (LL-100) |

**Notes**

- **Join method (D-041 update):** BK01 was not pre-staged. It was joined from its own console with `Add-Computer -DomainName ad.paknaoo.test -OUPath 'OU=Servers,OU=Computers,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test' -Credential (Get-Credential 'PAKNAOO\adm-sophie.clarke') -Restart` (as reported); the object was created by the join itself (check 14).
- **Explicit entries of the owner (check 16):** the listing was taken after the invalid test of check 15, so it does not show which entries existed before it. The entries are the subject of the D-070 update.
- **Ping in check 5:** the `ping` column of `Test-NetConnection` differs between rows for the same host (`False` with port 389, `True` with port 5985). Not interpreted; it stays with the earlier inconsistent ping results as an open observation.
- **Warnings from `Add-WBBackupTarget`:** (1) a backup on a remote shared folder may be accessible to others on the network; (2) recovery of individual files from DVDs or other removable media is not supported. The source of (2) is unknown: FS01 has no optical drive, and removing BK01's virtual DVD did not change it. INC009 recovered a single folder from this target, so (2) does not apply to it.
- **Schedule format:** the WSB trigger is stored as `2026-12-07T21:00:00`; the shadow copy triggers created with `New-ScheduledTaskTrigger` had `+00:00` and were changed to the same local format. Behaviour across the change to BST is not tested.
- **Execution policy on WKS-001:** `MachinePolicy RemoteSigned` (D-065); `Set-ExecutionPolicy -Scope Process Bypass` is overridden; the local script ran after `Unblock-File` (LL-101).
- **Evaluation licences**, measured on 2026-12-06 (Output): DC01 to 2027-04-13 and FS01 to 2027-04-27, one rearm left each; WKS-001 to 2027-01-23, two rearms left. BK01 and WKS-002 not yet measured.

## Evidence not captured

- The raw transcript of sessions 3 and 4 (`phase16_wks-001_2026-12-07.txt`, 93,167 bytes) stays in `evidence-raw/` and was not used for this page: checks 13 and 28–51 are recorded as reported from the build session, and the Output section below covers sessions 1 and 2 only. In session 3 two PowerShell windows wrote to the same transcript (LL-097).
- Session 1 on the BK01 console (checks 5, 10, 11) exists only as screenshots.
- No evidence of the SERVERS rule with the wrong port (check 3), of BK01's final 2 GB memory setting (check 8), or of the `Add-Computer` command itself, run on the BK01 console (check 14).
- The FW01 configuration exports before and after the update stay on the host: the repository never holds OPNsense XML.
- The JSON marker file, the `.vhdx` and the WSB XML metadata stay on BK01.

## Output

BK01 `.vmx`, selected lines (2026-12-05):

```text
tools.syncTime = "FALSE"
time.synchronize.continue = "FALSE"
time.synchronize.restore = "FALSE"
time.synchronize.resume.disk = "FALSE"
time.synchronize.shrink = "FALSE"
time.synchronize.tools.startup = "FALSE"
time.synchronize.tools.enable = "FALSE"
time.synchronize.resume.host = "FALSE"
nvme0:0.fileName = "BK01.vmdk"
nvme0:1.fileName = "BK01-0.vmdk"
ethernet0.connectionType = "custom"
ethernet0.addressType = "static"
ethernet0.virtualDev = "e1000e"
ethernet0.address = "00:50:56:2B:C7:62"
ethernet0.vnet = "VMnet14"
```

Session 2 start (2026-12-06, WKS-001, prompts shortened):

```text
PS> Invoke-Command -ComputerName DC01 -ArgumentList $n { param($n) hostname; Resolve-DnsName $n -Type A | Where-Object Type -eq 'A' | Select-Object -First 1 Name, IPAddress }
DC01
Name      : e13678.dscb.akamaiedge.net
IPAddress : 2.16.178.75
PS> Test-NetConnection 10.20.20.20 -Port 445 | Select-Object RemoteAddress, TcpTestSucceeded
10.20.20.20               True
PS> Invoke-Command -ComputerName DC01, FS01 -ScriptBlock $q | Select-Object Host, Status, DaysLeft, Expires, RearmLeft
Host : DC01    Status : 1   DaysLeft : 128.3   Expires : 2027-04-13   RearmLeft : 1
Host : FS01    Status : 1   DaysLeft : 142.1   Expires : 2027-04-27   RearmLeft : 1
PS> & $q
Host : WKS-001 Status : 1   DaysLeft : 47.9    Expires : 2027-01-23   RearmLeft : 2
```

Computer object and join (check 14):

```text
PS> $c | Select-Object DistinguishedName, DNSHostName, whenCreated, 'mS-DS-CreatorSID'
DistinguishedName                                                   DNSHostName          whenCreated         mS-DS-CreatorSID
CN=BK01,OU=Servers,OU=Computers,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test BK01.ad.paknaoo.test 06/12/2026 14:35:44
PS> $acl.Owner
PAKNAOO\adm-sophie.clarke
PS> $acl.Access | Where-Object IdentityReference -like '*OWNER RIGHTS*' | Select-Object IdentityReference, ActiveDirectoryRights, IsInherited
OWNER RIGHTS                ReadControl        True
PS> Invoke-Command -ComputerName DC01 { Get-WinEvent -FilterHashtable @{LogName='Security'; Id=4741; StartTime=[datetime]'2026-12-06 14:30:00'} | … }
TimeCreated           Id Subject           Target
06/12/2026 14:35:44 4741 adm-sophie.clarke BK01$
PS> Resolve-DnsName BK01 | Select-Object Name, IPAddress
BK01.ad.paknaoo.test 10.20.30.10
PS> Resolve-DnsName 10.20.30.10 | Select-Object Name, NameHost
10.30.20.10.in-addr.arpa BK01.ad.paknaoo.test
```

Invalid test, clean-up and the owner's test (checks 15–17):

```text
PS> whoami
paknaoo\administrator
PS> dsacls (Get-ADComputer BK01).DistinguishedName /G 'PAKNAOO\adm-sophie.clarke:RPWP;msDS-AllowedToActOnBehalfOfOtherIdentity' 2>&1 | Select-Object -Last 4
…
The command completed successfully
PS> (Get-Acl "AD:$dn").Access | Where-Object { -not $_.IsInherited -and $_.IdentityReference -like '*adm-sophie*' } | Select-Object IdentityReference, ActiveDirectoryRights, ObjectType
PAKNAOO\adm-sophie.clarke DeleteTree, ExtendedRight, Delete, GenericRead 00000000-0000-0000-0000-000000000000
PAKNAOO\adm-sophie.clarke                    ReadProperty, WriteProperty 3f78c3e5-f79a-46bd-a0b8-9d18116ddc79
PAKNAOO\adm-sophie.clarke                                  WriteProperty 4c164200-20c0-11d0-a768-00aa006e0529
PAKNAOO\adm-sophie.clarke                                           Self f3a64788-5306-11d1-a9c5-0000f80367c1
PAKNAOO\adm-sophie.clarke                                           Self 72e39547-7b18-11d1-adef-00c04fd8d5cd
PAKNAOO\adm-sophie.clarke                                  WriteProperty 3e0abfd0-126a-11d0-a060-00aa006c33ed
PAKNAOO\adm-sophie.clarke                                  WriteProperty bf967953-0de6-11d0-a285-00aa003049e2
PAKNAOO\adm-sophie.clarke                                  WriteProperty bf967950-0de6-11d0-a285-00aa003049e2
PAKNAOO\adm-sophie.clarke                                  WriteProperty 5f202010-79a5-11d0-9020-00c04fc2d4cf
PS> dsacls $dn /R 'PAKNAOO\adm-sophie.clarke' | Select-Object -Last 1
The command completed successfully
PS> (Get-Acl "AD:$dn").Access | Where-Object { -not $_.IsInherited -and $_.IdentityReference -like '*adm-sophie*' } | Measure-Object | Select-Object Count
    0
#   GUIDs resolved against the schema and CN=Extended-Rights:
3f78c3e5-…  msDS-AllowedToActOnBehalfOfOtherIdentity
4c164200-…    XR: Account Restrictions
f3a64788-…  servicePrincipalName  XR: Validated write to service principal name
72e39547-…  dNSHostName  XR: Validated write to DNS host name DNS Host Name Attributes
3e0abfd0-…  sAMAccountName
bf967953-…  displayName
bf967950-…  description
5f202010-…    XR: Logon Information
#   runas /user:PAKNAOO\adm-sophie.clarke powershell.exe   (screenshot)
PS> whoami; hostname
paknaoo\adm-sophie.clarke
WKS-001
PS> dsacls (Get-ADComputer BK01).DistinguishedName /G 'PAKNAOO\adm-sophie.clarke:RPWP;msDS-AllowedToActOnBehalfOfOtherIdentity' 2>&1 | Select-Object -Last 4
Access is denied.
The command failed to complete successfully.
```

Time, NetBIOS, policies and LAPS on BK01 (checks 12, 18–20):

```text
BK01
--- time: before
DC01.ad.paknaoo.test
--- time: after
DC01.ad.paknaoo.test
--- NetBIOS: before
TcpipNetbiosOptions = 0
--- NetBIOS: after
TcpipNetbiosOptions = 2

--- applied GPOs
Default Domain Policy
GPO-Audit-Policy
GPO-CMP-Inactivity-Lock
GPO-SRV-LAPS
GPO-SRV-WinRM-Restriction
Local Group Policy
--- inactivity limit
900
--- LAPS  (trimmed)
14:46:34 10052 LAPS is processing the current policy per normal background scheduling.
14:46:34 10016 The managed account password does not need to be updated at this time.
14:46:34 10004 LAPS policy processing succeeded.
14:54:43 10054 LAPS is processing the current policy in response to a Group Policy change notification.
14:54:43 10016 The managed account password does not need to be updated at this time.
14:54:43 10004 LAPS policy processing succeeded.
PS> Get-LapsADPassword -Identity BK01 | Select-Object ComputerName, Source, DecryptionStatus, AuthorizedDecryptor, PasswordUpdateTime
ComputerName        : BK01
Source              : EncryptedPassword
DecryptionStatus    : Unauthorized
AuthorizedDecryptor : PAKNAOO\GG_IT_SYSADMINS
PasswordUpdateTime  : 06/12/2026 14:36:41
```

Disk and account (checks 21–22):

```text
Number : 0   FriendlyName : VMware Virtual NVMe Disk   GB : 60   PartitionStyle : GPT   OperationalStatus : Online
Number : 1   FriendlyName : VMware Virtual NVMe Disk   GB : 80   PartitionStyle : RAW   OperationalStatus : Online
DriveLetter : D   DriveType : CD-ROM   FileSystemLabel : SSS_X64FREE_EN-US_DV9    (ISO ejected before the second listing)

PS> Invoke-Command -ComputerName BK01 { $raw = @(Get-Disk | Where-Object { $_.PartitionStyle -eq 'RAW' -and [math]::Round($_.Size/1GB) -eq 80 }) … }
DriveLetter     : E
FileSystemLabel : Backup
GB              : 80

PS> Get-ADUser svc-backup -Properties MemberOf, PasswordNeverExpires, Description | Select-Object SamAccountName, Enabled, PasswordNeverExpires, Description, @{n='Groups';e={$_.MemberOf.Count}}
SamAccountName       : svc-backup
Enabled              : True
PasswordNeverExpires : True
Description          : Windows Server Backup on FS01: write to \\BK01\Backup$ only (phase 16)    (first version; see check 22)
Groups               : 0
```

Shares and NTFS (checks 23–27):

```text
E:\Backup BUILTIN\Administrators:(F)
          PAKNAOO\svc-backup:(OI)(CI)(M)
          BUILTIN\Administrators:(OI)(CI)(F)
          NT AUTHORITY\SYSTEM:(OI)(CI)(F)
E:\Status BUILTIN\Administrators:(F)
          PAKNAOO\FS01$:(OI)(CI)(M)
          BUILTIN\Administrators:(OI)(CI)(F)
          NT AUTHORITY\SYSTEM:(OI)(CI)(F)
Name : Backup$   Path : E:\Backup   EncryptData : True
Name : Status$   Path : E:\Status   EncryptData : True
Backup$:  BUILTIN\Administrators Full · PAKNAOO\svc-backup Change
Status$:  BUILTIN\Administrators Full · PAKNAOO\FS01$ Change

PS> Invoke-Command -ComputerName FS01 { hostname; Test-NetConnection BK01 -Port 445 … }
FS01
RemoteAddress    : 10.20.30.10
TcpTestSucceeded : True

E:\ BUILTIN\Administrators:(OI)(CI)(F)
    NT AUTHORITY\SYSTEM:(OI)(CI)(F)
    CREATOR OWNER:(OI)(CI)(IO)(F)
    BUILTIN\Users:(OI)(CI)(RX)
    BUILTIN\Users:(CI)(AD)
    BUILTIN\Users:(CI)(IO)(WD)
    Everyone:(RX)
1) after New-Item:
E:\AclTest BUILTIN\Administrators:(F)
           BUILTIN\Administrators:(I)(OI)(CI)(F)
           NT AUTHORITY\SYSTEM:(I)(OI)(CI)(F)
           CREATOR OWNER:(I)(OI)(CI)(IO)(F)
           …
2) after /inheritance:r:
E:\AclTest BUILTIN\Administrators:(F)
3) after /grant:r Admins:
E:\AclTest BUILTIN\Administrators:(F)
           BUILTIN\Administrators:(OI)(CI)(F)
Owner: BUILTIN\Administrators

PS> Invoke-Command -ComputerName BK01 { foreach ($d in 'E:\Backup','E:\Status') { icacls $d /remove:g 'BUILTIN\Administrators'; icacls $d /grant:r 'BUILTIN\Administrators:(OI)(CI)F'; icacls $d } }
E:\Backup BUILTIN\Administrators:(OI)(CI)(F)
          PAKNAOO\svc-backup:(OI)(CI)(M)
          NT AUTHORITY\SYSTEM:(OI)(CI)(F)
E:\Status BUILTIN\Administrators:(OI)(CI)(F)
          PAKNAOO\FS01$:(OI)(CI)(M)
          NT AUTHORITY\SYSTEM:(OI)(CI)(F)
```
