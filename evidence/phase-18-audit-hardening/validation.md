# Phase 18 — Audit verification and hardening: validation

**Date:** 2026-12-12, three sessions (10:00–12:10: inventory, D-085 – D-090, break-glass test; 13:08–13:35: LAPS check after a reboot, FW01 logging, script tests; 20:45–21:33: D-092, the 21:00 and 21:30 jobs) · **Validated from:** WKS-001 as `PAKNAOO\Administrator` (elevated, servers through `Invoke-Command`); WKS-002 as `fiona.grant` (check 47); FW01 web GUI · **Script:** [`scripts/18-Set-AuditAndTier0.ps1`](../../scripts/18-Set-AuditAndTier0.ps1) · **Decisions:** D-085 – D-092, D-070 update (Phase 18) · **Lessons:** LL-108 – LL-112 · **Incidents:** none

All times are lab local time (GMT). The domain SID is shortened to `S-1-5-21-…`.

## Checks

### Audit baseline (read-only inventory)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | Effective audit policy on DC01, FS01, BK01 | `auditpol /get /category:* /r \| ConvertFrom-Csv`, subcategories not *No Auditing* | Kerberos audited, File Share not | 17 identical subcategories on all three, including Kerberos Authentication Service and Directory Service Changes (Success and Failure); File Share not audited |
| 2 | Advanced audit enforced | `SCENoApplyLegacyAuditPolicy` | 1 | 1 on all three |
| 3 | Security log | `Get-WinEvent -ListLog Security`; oldest event | Size recorded | 256 MB, circular on all three. Records / oldest event: DC01 122,106 / 2026-10-16 06:58:09; FS01 26,081 / 2026-10-29 16:58:35; BK01 5,229 / 2026-12-05 23:30:36 — the build date of each server, so no log has wrapped |
| 4 | Command line in event 4688 | `ProcessCreationIncludeCmdLine_Enabled` | 1 | 1 on all three |
| 5 | GPO inventory | `Get-GPOReport -ReportType Xml` for each GPO | 11 GPOs | 11. GPO-Audit-Policy is linked at the domain root, which is why DC01 and the servers have the same audit policy; it also sets the log size and command lines in 4688. No GPO sets a *Deny* logon right; only the Default Domain Controllers Policy sets logon rights (batch and interactive allow) |
| 6 | How GPO-Audit-Policy stores Advanced Audit | `audit.csv` in SYSVOL; `gPCMachineExtensionNames`; versions | — | `audit.csv`, ASCII, 17 subcategories; Advanced Audit client-side extension `{F3CCC681-…}{0F3F3735-…}` registered; version 28 in AD and in SYSVOL. Used as the pattern for D-087 |

### `svc-backup` before the hardening (D-088)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 7 | Account | `Get-ADUser svc-backup -Properties MemberOf, LogonWorkstations, ServicePrincipalName` | No groups | No group memberships, no workstation restriction, no SPN; last logon 2026-12-07 07:35:55 |
| 8 | Effective logon rights | `secedit /export /areas USER_RIGHTS` on DC01, FS01, BK01 | — | FS01 and BK01: `SeInteractiveLogonRight = *S-1-5-32-544,*S-1-5-32-545,*S-1-5-32-551` — 545 is Users, which contains Domain Users, so the account could log on locally. `SeBatchLogonRight = *S-1-5-32-544,*S-1-5-32-551,*S-1-5-32-559` on all three |
| 9 | Logons of the last 7 days | Event 4624 with target `svc-backup`, by logon type; FS01 also with the WSB events | — | FS01: type 4 (batch) ×13, process `svchost.exe`, subject `FS01$` — one shortly before event 1 of each scheduled run, the rest at configuration changes on 2026-12-07; type 8 ×28, all on 2026-12-07 07:39–09:19, in groups with `wsmprovhost.exe` (Administrator) and `wbengine.exe` in the same second: Windows Server Backup configured with the credential from a remote session in Phase 16 (LL-095), not the production backup. BK01: type 3 (network) ×51. DC01: type 3 ×1, Kerberos from 10.20.20.20 at 2026-12-07 08:04:00 (Notes) |

### Computer object ACLs (D-070 update)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 10 | Owners and role entries | `Get-Acl AD:<computer>`, non-inherited entries for `adm-*` or `GG_IT_*` | — | Owners: BK01 `adm-sophie.clarke`, FS01 and WKS-001 Domain Admins, WKS-002 `adm-ewan.campbell`. No entries for `adm-*` or `GG_IT_*` |
| 11 | All non-inherited entries on BK01 and WKS-002 | `Get-Acl`, GUIDs resolved through a map of 1861 schema and extended-right GUIDs | — | The same 12 entries on both: SELF, Authenticated Users, SYSTEM, Account Operators (S-1-5-32-548), Domain Admins, Everyone *Change Password*, SELF *Personal Information*, SPN and DNS host name, Print Operators (-550), Windows Authorization Access Group (-560), Cert Publishers. No entry for the accounts that joined them — those were removed with `dsacls /R` in Phases 15 and 16 (Notes) |

### `OU=Domain Controllers` protection (D-085)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 12 | Protection | `Get-ADOrganizationalUnit -Filter * -Properties ProtectedFromAccidentalDeletion` before; `Set-ADOrganizationalUnit`; Deny entries after | Protected | PASS — before: `OU=Domain Controllers` the only unprotected OU; after: `Protected: True`, `DENY \| Everyone \| DeleteTree, Delete` |

### Directory change auditing (D-086, LL-108)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 13 | SACL on `OU=PAKNAOO` before | `Get-Acl -Audit` with GUIDs resolved | — | Two inherited entries only: Everyone, WriteProperty, Success, on `gPLink` and `gPOptions` of OUs |
| 14 | Test before the change | Create `OU=TEST-AUDIT-1`, a group in it, change its description, delete both; events on DC01 | — | 4727, 4737, 4730 for the group at 11:19:45; **no** 5136/5137/5141: creating and deleting an OU left no trace |
| 15 | SACL entry added | `AddAuditRule`, `Set-Acl`; `Get-Acl -Audit` | New explicit entry | PASS — Everyone, `CreateChild, DeleteChild, WriteProperty, DeleteTree, Delete`, Success, all properties, inheritance All; the two inherited entries remain |
| 16 | Test after the change | Same test with `OU=TEST-AUDIT-2`; events on DC01 | 5137, 5136, 5141 | PASS — 4727, 4737, 4730 at 11:21:40; at 11:21:43: 5137 for the OU and the group, 5136 for `objectClass` (both), `groupType`, `sAMAccountName` and `description`, 5141 for the group and the OU. The first query, right after the test, returned only the 47xx events (LL-108) |
| 17 | Volume | 5136 on DC01 since 11:22, by attribute | — | 112 between 11:22 and 13:15, mostly phase work: `gPLink` 29, `versionNumber` 21, `flags` 15, `displayName` 9, `objectClass` 7, `msLAPS-PasswordExpirationTime` 6. Includes GPO objects in `CN=Policies`, audited before D-086 (as reported). Daily volume for `OU=PAKNAOO` alone: open |

### AD Recycle Bin (D-090)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 18 | Before | `Get-ADOptionalFeature`; forest mode; `tombstoneLifetime` | — | Not enabled; Windows2025Forest; `tombstoneLifetime` 180 |
| 19 | Enable | `Enable-ADOptionalFeature … -Scope ForestOrConfigurationSet`, confirmed with `Y` | Enabled | PASS — warning that the action is irreversible; scope `CN=Partitions,CN=Configuration,…`; `msDS-deletedObjectLifetime` not set, so deleted objects follow `tombstoneLifetime` (180 days) |
| 20 | Restore with group membership | `OU=TEST-RB`, group `GG_TEST_RB` with `fiona.grant`; `Remove-ADGroup`; `Get-ADObject -IncludeDeletedObjects`; `Restore-ADObject` | Group back with its member | PASS — deleted object `GG_TEST_RB DEL:<guid>`, `isDeleted True`, `lastKnownParent OU=TEST-RB,…`; restored to `CN=GG_TEST_RB,OU=TEST-RB,…` with member `CN=Fiona Grant`. Test OU and group removed afterwards |
| 21 | Events | 4728, 5136, 5137, 5138, 5141 on DC01 | 5141, 5138 | PASS — 4728 at 11:51:24; 5137, 5136, 5141, **5138** (restored from `CN=Deleted Objects`) and the clean-up 5141s, all stamped 11:51:29 (LL-108) |
| 22 | Recycle Bin scopes | Second read, after the test | — | Now also `CN=NTDS Settings,CN=DC01,…`; the restore worked before this scope appeared (Notes) |

### File Share auditing on FS01 (D-087, LL-109, LL-111)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 23 | GPO | `audit.csv` (ASCII, as in GPO-Audit-Policy); `gPCMachineExtensionNames`; versions; `Get-GPPermission`; link | One subcategory, FS01 only | PASS — one line, *Audit File Share*, Success and Failure; Advanced Audit extension registered; version 1 in AD and SYSVOL; user settings disabled; `FS01$` GpoApply, Authenticated Users GpoRead; linked to `OU=Servers` (link 4) |
| 24 | Effective policy | `gpupdate`, `auditpol` on FS01 and BK01 | FS01 18, BK01 17 | PASS — FS01: File Share Success and Failure, Detailed File Share not audited, 18 subcategories; BK01, in the same OU but outside the filter: File Share not audited, 17 |
| 25 | Share change test | Temporary `AuditTest$` with Read for Domain Users, changed to Change, opened from WKS-001, removed | 5142, 5143, 5140, 5144 | PASS — 5142 (added) 11:38:29; 5143 (modified) 11:38:30; 5140 (accessed, from 10.20.10.100) 11:38:30; 5144 (deleted) 11:38:31; all by Administrator |
| 26 | Who and what changed | 5143 properties by index | Old and new permissions | PASS — [1] `Administrator`, [5] `\\*\AuditTest$`, [6] `D:\AuditTest`, [13] old `(A;;0x1200a9;;;S-1-5-21-…-513)` = Read for Domain Users, [14] new `(A;;0x1301bf;;;S-1-5-21-…-513)` = Change. The first parse matched the path `D:\AuditTest` as SDDL (LL-111) |

### Deny local and RDP logon for `svc-backup` (D-088)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 27 | GPO | `GptTmpl.inf` (Unicode, as in GPO-Audit-Policy); extension; versions; permissions; report; link | Two Deny rights for the account's SID | PASS — `SeDenyInteractiveLogonRight` and `SeDenyRemoteInteractiveLogonRight` = `*S-1-5-21-…-1160`; Security extension `{827D319E-…}{803E14A0-…}`; version 1; user settings disabled; Authenticated Users GpoApply; the report shows both rights and `svc-backup`; linked at the domain root (link 3) |
| 28 | Effective rights | `gpupdate`; `secedit /export /areas USER_RIGHTS` on WKS-001, DC01, FS01, BK01 | Both Deny rights; batch unchanged | PASS — on all four; `SeBatchLogonRight` unchanged. DC01 shows the name `svc-backup` instead of the SID (Notes) |
| 29 | Negative test | `runas /user:PAKNAOO\svc-backup cmd` on WKS-001 | Refused | PASS — `1385: Logon failure: the user has not been granted the requested logon type at this computer.` |
| 30 | Event | 4625 on WKS-001 | Type 2, `0xC000015B` | PASS — 11:47:37, `svc-backup`, type 2, status `0xC000015B`, sub-status `0x0`, process `svchost.exe` |
| 31 | Lockout counter | `Get-ADUser -Properties badPwdCount, LockedOut` | 0 | PASS — `badPwdCount 0`, not locked out |
| 32 | 21:00 backup after the change | WSB and Security events on FS01; type 3 logons on BK01; marker | Runs as before | PASS — 4624 type 4 at 21:00:02; event 1 at 21:00:10, events 4 and 14 at 21:00:56; no 4625; 4 type 3 logons on BK01; `FS01_backup_status.json` 21:01:35 |

### BK01 as a Tier 0 asset (D-089)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 33 | Starting point | OU of BK01; inherited GPOs; `Get-LapsADPassword`; Domain Admins; local Administrators on BK01; Account Operators; ACL of `OU=Servers`; `Find-LapsADExtendedRights` | — | BK01 in `OU=Servers` with FS01; decryptor `GG_IT_SYSADMINS`, so the Administrator gets *Unauthorized*; Domain Admins: Administrator only; local Administrators on BK01: `BK01\Administrator` and Domain Admins only; Account Operators empty. `OU=Servers` grants `GG_IT_SYSADMINS` computer create/delete, LAPS read and reset, and *Reset Password*; LAPS rights holders include `GG_IT_SYSADMINS` |
| 34 | Tier 0 group | `New-ADGroup`; members; SID | Empty | PASS — `GG_T0_ADMINS` in `OU=Security,OU=Groups`, empty, `S-1-5-21-…-1164` |
| 35 | Tier 0 OU | `New-ADOrganizationalUnit`; ACL; `Find-LapsADExtendedRights` | Protected; LAPS read for `GG_T0_ADMINS` only | PASS — `OU=Tier0Servers,OU=Computers,OU=PAKNAOO`, protected; `OWNER RIGHTS` ReadControl on computers; LAPS computer self permission; `GG_T0_ADMINS` read on `msLAPS-EncryptedPassword`, history and `msLAPS-Password`; rights holders SYSTEM, Domain Admins, `GG_T0_ADMINS`, Enterprise Admins, BUILTIN\Administrators. No `GG_IT_*` or `adm-*` entries |
| 36 | GPO-T0-LAPS | `Get-GPRegistryValue` against GPO-SRV-LAPS; links | Same settings, other decryptor | PASS — `BackupDirectory 2`, `PasswordAgeDays 30`, `PasswordLength 20`, `PasswordComplexity 4`, `ADPasswordEncryptionEnabled 1`, `ADEncryptedPasswordHistorySize 6`, as in GPO-SRV-LAPS; `ADPasswordEncryptionPrincipal` `…-1164` (GPO-SRV-LAPS: `…-1155`). Links on the new OU: GPO-SRV-WinRM-Restriction, GPO-CMP-Inactivity-Lock, GPO-T0-LAPS; inherited: Default Domain Policy, GPO-Audit-Policy, GPO-CMP-SvcBackup-Deny-Logon |
| 37 | BK01 moved, owner | `Move-ADObject`; `SetOwner`; `gpresult /scope computer /r` on BK01 | Six GPOs applied | PASS — `CN=BK01,OU=Tier0Servers,…`; owner Domain Admins; applied: GPO-SRV-WinRM-Restriction, GPO-CMP-Inactivity-Lock, GPO-T0-LAPS, Default Domain Policy, GPO-Audit-Policy, GPO-CMP-SvcBackup-Deny-Logon |
| 38 | Password re-encrypted for the new decryptor | `Reset-LapsPassword` on BK01; LAPS log; `Get-LapsADPassword` | Decryptor `GG_T0_ADMINS` | PASS — LAPS events at 11:59:49: 10014 (administrator-initiated reset), 10055, 10018 (AD updated), 10020 (local account updated), 10004 (policy processing succeeded); decryptor `PAKNAOO\GG_T0_ADMINS`, decryption *Unauthorized* for the Administrator; expires 2027-01-11 11:59:49 |

### Break-glass read and LL-110

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 39 | Read as a member | Administrator added to `GG_T0_ADMINS`; `klist purge`; `Get-LapsADPassword` | Success | PASS — `Decryption Success` (status only, no password shown) |
| 40 | Read after removal | Removed from the group; `klist purge`; same read | Unauthorized | **Not as expected** — `Decryption Success` |
| 41 | Group changes recorded | 4728, 4729 on DC01; members | Both events | PASS — 4728 at 12:01:38 and 4729 at 12:01:39, by Administrator; group empty |
| 42 | Further attempts on WKS-001 | New process; second `klist purge` (new TGT 12:04:17); `Reset-LapsPassword` on BK01 (updated 12:04:17) | Unauthorized | `Decryption Success` after each |
| 43 | Same account on DC01 | `Get-LapsADPassword` in `Invoke-Command DC01` | Unauthorized | PASS — `Decryption Unauthorized` (DC01 never decrypted the password) |
| 44 | After a WKS-001 reboot | Boot 13:08:44; same read | Unauthorized | `Decryption Success` — LL-110, open |

### FW01 logging on both SMB rules to BK01 (D-091)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 45 | Rules | Firewall → Rules → SERVERS — [screenshot](screenshots/phase18_fw01_servers_rules_log.png) | Logging on both | PASS — *FS01 to BK01* and *DC01 to BK01* both logged; 20 entries |
| 46 | Entries in Live View | `Test-NetConnection BK01 -Port 445` from DC01 and FS01 (13:14:18 and 13:14:19 by their clocks); Live View by label — [FS01 test](screenshots/phase18_fw01_liveview_bk01_445.png), [DC01](screenshots/phase18_fw01_liveview_dc01_bk01_445.png), [FS01 backup](screenshots/phase18_fw01_liveview_fs01_bk01_backup.png) | Passes with the rule label | PASS — *FS01 to BK01*: test at 13:14:12 (`rulenr 103`), four connections of the backup at 21:00:09–21:00:13. *DC01 to BK01*: test at 13:14:11, four connections of the morning DC01-Backup run at 09:57:39 |

### Kerberos user logon, audit verification

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 47 | Two wrong passwords, then the right one, as `fiona.grant` on WKS-002 | 4768, 4769, 4771, 4776, 4740 on DC01; `Get-ADUser -Properties LockedOut, badPwdCount, LastBadPasswordAttempt` | 4771 `0x18` ×2, then 4768 | PASS — 4771 status `0x18` at 11:29:50 and 11:30:00; 4768 `0x0` at 11:30:20; 4769 for `WKS-002$`, `DC01$`, `FS01$` and `krbtgt` at 11:30:20–11:30:22, all `0x0`; no 4740, no 4776; not locked out, `badPwdCount 0` after the successful logon, last bad attempt 11:30:00 |

### Scheduled jobs on 2026-12-12

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 48 | DC01-Backup catch-up after start | Boot times; task info; log | `Copy to BK01 OK`, `Errors: 0` | PASS — DC01 09:53:40, BK01 09:56:49; task 09:57:12; `Copy to BK01 OK` 09:57:44; `Errors: 0`, `LastResult 0`. BK01 had been up for 23 s when the task started |
| 49 | FS01 WSB catch-up after start | 4624 and WSB events on FS01 | Event 4 | PASS — type 4 at 10:03:04; event 1 10:03:22; events 4 and 14 10:04:31 |
| 50 | Evening start order | Boot times | D-083 | DC01 20:37:49, BK01 20:40:50, FS01 20:41:14 |
| 51 | DC01-Backup at 21:30 | Task info; log | `Errors: 0` | PASS — 21:30:01; `GPO backup OK: 14 GPOs`; `Copy to BK01 OK`; `due: False`; `Errors: 0`; `LastResult 0` |

### WKS-001 sleep (D-092) and the script

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 52 | Sleep on AC | `powercfg /getactivescheme`; `powercfg /query SCHEME_CURRENT SUB_SLEEP STANDBYIDLE`; `powercfg /change standby-timeout-ac 0` | 0 | PASS — Balanced plan; `0x00000384` (900 s) → `0x00000000`. Screen off after `0x0000012c` (300 s), unchanged |
| 53 | `18-Set-AuditAndTier0.ps1` on the existing state | Version line; run | All `[=]` | PASS — version 2026-12-12.1; 33 lines `[=]`, `Attention items: 0` |
| 54 | Drift | Protection removed from `OU=Domain Controllers`; run | One `[+]` | PASS — `[+] OU=Domain Controllers protected`, everything else `[=]` |
| 55 | Repeat | Run again | All `[=]` | PASS |

**Notes**

- **Creator entries on computer objects (check 11):** BK01 and WKS-002 have no entries for the accounts that joined them, but those entries were removed earlier: on WKS-002 with `dsacls /R 'PAKNAOO\adm-ewan.campbell'` (Phase 15) and on BK01 with `dsacls /R 'PAKNAOO\adm-sophie.clarke'` (Phase 16, check 16), which removes every entry of the account, including any granted at creation. This check therefore shows that the existing objects need no clean-up, not whether a delegated join adds creator entries to a new object (D-070 update). The build session's hypothesis that the entries come only with the machine account quota is not tested.
- **LL-110:** after one read as a member of `GG_T0_ADMINS`, WKS-001 kept decrypting BK01's password without the membership. Reads from WKS-001 now need no group change and so leave no 4728/4729. This is not an escalation — the Administrator can add itself to the group anyway — but it weakens the audit tripwire for that station. Why it happens was not established; the build session's hypothesis is that the client keeps and reuses a key it received from the DC.
- **Account Operators** keeps its default `CreateChild`/`DeleteChild` rights on the new OU, as on `OU=Servers` (as reported for `OU=Tier0Servers`); the group is empty and must stay empty.
- **`svc-backup` on DC01:** one network logon (Kerberos, from FS01) at 2026-12-07 08:04:00, the second the first scheduled FS01 run started; not repeated in five later runs. Not explained.
- **`krbtgt` service ticket at logon (check 47):** `fiona.grant` requested a service ticket for `krbtgt`. Hypothesis: a forwarded TGT for DC01, which is trusted for delegation (LL-104); not tested.
- **`secedit` on DC01** shows the account name instead of the SID. Not explained.
- **Recycle Bin scope:** `CN=NTDS Settings,CN=DC01` appeared only on a later read; the restore worked before that.
- **Marker write:** the `Status$` write at 21:01:35 created no new Live View entry. Hypothesis: it reused an open SMB connection; not tested.
- **FW01 time:** in the afternoon test the FW01 timestamps were about 7 s earlier than `Get-Date` taken after `Test-NetConnection`; at 21:00 they matched to the second. Probably the duration of `Test-NetConnection`; not measured.
- **Timing of 51xx events:** written 3–5 s after the matching 47xx events, sometimes with one timestamp for several operations (LL-108).
- **DC01-Backup catch-up margin:** passed with BK01 up for only 23 s (check 48); to be watched at each start.
- **Transcript:** the morning segment was restarted once with `Start-Transcript -Append` to the same file; WKS-001 was shut down at the end of the morning and restarted for the afternoon session.

## Evidence not captured

- The raw transcript (`phase18_wks-001_2026-12-12.txt`, 98,106 B; copy on the host checked at the same size) stays in `evidence-raw/`; trimmed extracts are below.
- The wrong passwords in check 47 were typed on WKS-002 at its logon screen (as reported); only the DC01 side is in the transcript.
- The Account Operators entries on `OU=Tier0Servers` are as reported; the transcript lists the OU's ACL filtered to `GG_*`, `OWNER RIGHTS`, `SELF` and `adm-*`.
- The D-091 change in the FW01 GUI is shown by its result (check 45), not by the edit itself.
- The daily volume of D-086 events is not yet measured (Phase 19).
- No LAPS password was displayed at any point: no `-AsPlainText`; only the decryption status was printed.

## Output

Audit baseline (checks 1–3; DC01 shown, FS01 and BK01 identical apart from the log):

```text
PS> Invoke-Command DC01, FS01, BK01 { auditpol /get /category:* /r | ConvertFrom-Csv | Where-Object { $_.'Inclusion Setting' -ne 'No Auditing' } | … }
DC01 | Security System Extension | Success and Failure
DC01 | System Integrity | Success and Failure
DC01 | Security State Change | Success and Failure
DC01 | Logon | Success and Failure
DC01 | Logoff | Success
DC01 | Account Lockout | Failure
DC01 | Special Logon | Success
DC01 | Process Creation | Success and Failure
DC01 | Audit Policy Change | Success
DC01 | Authentication Policy Change | Success
DC01 | Computer Account Management | Success and Failure
DC01 | Security Group Management | Success and Failure
DC01 | User Account Management | Success and Failure
DC01 | Directory Service Changes | Success and Failure
DC01 | Kerberos Service Ticket Operations | Success and Failure
DC01 | Kerberos Authentication Service | Success and Failure
DC01 | Credential Validation | Success and Failure
SCENoApplyLegacyAuditPolicy: 1
Security log: MaxMB 256 | Records 122106 | Mode Circular | Oldest 16/10/2026 06:58:09
Security log: MaxMB 256 | Records 26081 | Mode Circular | Oldest 29/10/2026 16:58:35     # FS01
Security log: MaxMB 256 | Records 5229 | Mode Circular | Oldest 05/12/2026 23:30:36      # BK01
```

`svc-backup` before the hardening (checks 8–9):

```text
BK01 | SeBatchLogonRight = *S-1-5-32-544,*S-1-5-32-551,*S-1-5-32-559
BK01 | SeInteractiveLogonRight = *S-1-5-32-544,*S-1-5-32-545,*S-1-5-32-551
FS01 | SeInteractiveLogonRight = *S-1-5-32-544,*S-1-5-32-545,*S-1-5-32-551
BK01 | svc-backup LogonType 3 | Count 51
FS01 | svc-backup LogonType 4 | Count 13
FS01 | svc-backup LogonType 8 | Count 28
DC01 | svc-backup LogonType 3 | Count 1
FS01 | 2026-12-07 07:59:25 | 4624 Type 8 | Proc C:\Windows\System32\wbengine.exe | … | Subject FS01$
FS01 | 2026-12-07 07:59:25 | 4624 Type 8 | Proc C:\Windows\System32\wsmprovhost.exe | … | Subject Administrator
FS01 | 2026-12-07 08:04:00 | 4624 Type 4 | Proc C:\Windows\System32\svchost.exe | … | Subject FS01$
FS01 | 2026-12-07 08:04:03 | WSB ID 1
FS01 | 2026-12-07 08:04:41 | WSB ID 4
DC01 | 2026-12-07 08:04:00 | 4624 Type 3 | Proc - | LogonProc Kerberos | Auth Kerberos | Subject - | IP 10.20.20.20
```

Computer object ACLs (checks 10–11):

```text
OBJ BK01 | Owner PAKNAOO\adm-sophie.clarke
OBJ FS01 | Owner PAKNAOO\Domain Admins
OBJ WKS-001 | Owner PAKNAOO\Domain Admins
OBJ WKS-002 | Owner PAKNAOO\adm-ewan.campbell
BK01 | NT AUTHORITY\SELF | CreateChild, DeleteChild | Allow | Obj (all)
BK01 | NT AUTHORITY\Authenticated Users | GenericRead | Allow | Obj (all)
BK01 | NT AUTHORITY\SYSTEM | GenericAll | Allow | Obj (all)
BK01 | S-1-5-32-548 | GenericAll | Allow | Obj (all)
BK01 | PAKNAOO\Domain Admins | GenericAll | Allow | Obj (all)
BK01 | Everyone | ExtendedRight | Allow | Obj Change Password
BK01 | NT AUTHORITY\SELF | ReadProperty, WriteProperty | Allow | Obj Personal Information
BK01 | NT AUTHORITY\SELF | Self | Allow | Obj Validated write to service principal name
BK01 | NT AUTHORITY\SELF | Self | Allow | Obj DNS Host Name Attributes
BK01 | S-1-5-32-550 | CreateChild, DeleteChild | Allow | Obj printQueue
BK01 | S-1-5-32-560 | ReadProperty | Allow | Obj tokenGroupsGlobalAndUniversal
BK01 | PAKNAOO\Cert Publishers | ReadProperty, WriteProperty | Allow | Obj userCertificate
#   WKS-002: the same 12 entries
```

D-085 and the SACL on `OU=PAKNAOO` (checks 12–15):

```text
Unprotected OU: OU=Domain Controllers,DC=ad,DC=paknaoo,DC=test
Protected: True
DENY | Everyone | DeleteTree, Delete
SACL PAKNAOO | Everyone | WriteProperty | Success | Obj gPLink | InhObj organizationalUnit | All
SACL PAKNAOO | Everyone | WriteProperty | Success | Obj gPOptions | InhObj organizationalUnit | All
[+] SACL rule added
SACL PAKNAOO | Everyone | CreateChild, DeleteChild, WriteProperty, DeleteTree, Delete | Success | All | Obj 00000000-0000-0000-0000-000000000000 | Inherited False
SACL PAKNAOO | Everyone | WriteProperty | Success | All | Obj f30e3bbe-9ff0-11d1-b603-0000f80367c1 | Inherited True
SACL PAKNAOO | Everyone | WriteProperty | Success | All | Obj f30e3bbf-9ff0-11d1-b603-0000f80367c1 | Inherited True
```

Directory change test before and after (checks 14, 16):

```text
BEFORE | 11:19:45 | 4727 | GG_TEST_AUDIT1
BEFORE | 11:19:45 | 4737 | GG_TEST_AUDIT1
BEFORE | 11:19:45 | 4730 | GG_TEST_AUDIT1
AFTER | 11:21:40 | 4727 | GG_TEST_AUDIT2
AFTER | 11:21:40 | 4737 | GG_TEST_AUDIT2
AFTER | 11:21:40 | 4730 | GG_TEST_AUDIT2
AFTER | 11:21:43 | 5137 | OU=TEST-AUDIT-2,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test | class organizationalUnit
AFTER | 11:21:43 | 5136 | OU=TEST-AUDIT-2,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test | attr objectClass | op %%14674
AFTER | 11:21:43 | 5137 | CN=GG_TEST_AUDIT2,OU=TEST-AUDIT-2,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test | class group
AFTER | 11:21:43 | 5136 | CN=GG_TEST_AUDIT2,OU=TEST-AUDIT-2,… | attr objectClass | op %%14674
AFTER | 11:21:43 | 5136 | CN=GG_TEST_AUDIT2,OU=TEST-AUDIT-2,… | attr groupType | op %%14674
AFTER | 11:21:43 | 5136 | CN=GG_TEST_AUDIT2,OU=TEST-AUDIT-2,… | attr sAMAccountName | op %%14674
AFTER | 11:21:43 | 5136 | CN=GG_TEST_AUDIT2,OU=TEST-AUDIT-2,… | attr description | op %%14674
AFTER | 11:21:43 | 5141 | CN=GG_TEST_AUDIT2,OU=TEST-AUDIT-2,… | class group
AFTER | 11:21:43 | 5141 | OU=TEST-AUDIT-2,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test | class organizationalUnit
```

AD Recycle Bin (checks 18–22):

```text
RecycleBin scopes: [] | ForestMode Windows2025Forest
tombstoneLifetime: [180]
WARNING: Enabling 'Recycle Bin Feature' on 'CN=Partitions,CN=Configuration,DC=ad,DC=paknaoo,DC=test' is an irreversible action! …
[+] Enable requested
RecycleBin scopes: [CN=Partitions,CN=Configuration,DC=ad,DC=paknaoo,DC=test]
deletedObjectLifetime: [] (empty = tombstoneLifetime 180)
Deleted: GG_TEST_RB DEL:<guid> | isDeleted True | lastKnownParent OU=TEST-RB,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test
Restored: CN=GG_TEST_RB,OU=TEST-RB,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test | Members: CN=Fiona Grant
Cleanup: OU exists False | fiona in GG_TEST_RB False
11:51:24 | 4728 | member added to GG_TEST_RB
11:51:29 | 5141 | CN=GG_TEST_RB,OU=TEST-RB,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test
11:51:29 | 5138 | CN=GG_TEST_RB\0ADEL:<guid>,CN=Deleted Objects,DC=ad,DC=paknaoo,DC=test
RecycleBin scopes (after test): [CN=Partitions,CN=Configuration,…; CN=NTDS Settings,CN=DC01,CN=Servers,CN=Default-First-Site-Name,CN=Sites,CN=Configuration,…]
```

File Share auditing (checks 23–26):

```text
PERM | FS01$ | GpoApply
PERM | Authenticated Users | GpoRead
LINK 4 | GPO-SRV-FS01-Audit-FileShare | Enabled True
FS01 | File Share: Success and Failure | Detailed File Share: No Auditing | Enabled subcategories: 18
BK01 | File Share: No Auditing | Detailed File Share: No Auditing | Enabled subcategories: 17
Share access now: PAKNAOO\Domain Users=Change
Cleanup: share exists False | folder exists False
5143 [1] Administrator
5143 [5] \\*\AuditTest$
5143 [6] D:\AuditTest
5143 [13] O:SYG:SYD:(A;;0x1200a9;;;S-1-5-21-…-513)
5143 [14] O:SYG:SYD:(A;;0x1301bf;;;S-1-5-21-…-513)
#   events, by time: 5142 11:38:29 | 5143 11:38:30 | 5140 11:38:30, ip 10.20.10.100 | 5144 11:38:31 — all by Administrator
```

Deny logon for `svc-backup` (checks 27–31):

```text
[Privilege Rights]
SeDenyInteractiveLogonRight = *S-1-5-21-…-1160
SeDenyRemoteInteractiveLogonRight = *S-1-5-21-…-1160
Report: UserRights SeDenyInteractiveLogonRight,SeDenyRemoteInteractiveLogonRight | mentions svc-backup True | Links []
LINK 3 | GPO-CMP-SvcBackup-Deny-Logon | Enabled True
WKS-001 | SeBatchLogonRight = *S-1-5-32-544,*S-1-5-32-551,*S-1-5-32-559
WKS-001 | SeDenyInteractiveLogonRight = *S-1-5-21-…-1160
FS01 | SeDenyRemoteInteractiveLogonRight = *S-1-5-21-…-1160
DC01 | SeDenyInteractiveLogonRight = svc-backup
BK01 | SeDenyInteractiveLogonRight = *S-1-5-21-…-1160
PS> runas /user:PAKNAOO\svc-backup cmd
RUNAS ERROR: Unable to run - cmd
1385: Logon failure: the user has not been granted the requested logon type at this computer.
11:47:37 | 4625 | user svc-backup | type 2 | status 0xC000015B | sub 0x0 | proc C:\Windows\System32\svchost.exe
svc-backup badPwdCount 0 | LockedOut False
```

The 21:00 backup after D-088 (check 32):

```text
FS01 WSB 21:00:10 | ID 1
FS01 WSB 21:00:56 | ID 4
FS01 WSB 21:00:56 | ID 14
FS01 21:00:02 | 4624 | svc-backup type 4
BK01 svc-backup type 3 since 20:00: 4
BK01 Status$ | FS01_backup_status.json | 2026-12-12 21:01:35
```

BK01 as Tier 0 (checks 33–38):

```text
BK01: CN=BK01,OU=Servers,OU=Computers,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test
LAPS BK01 | Source EncryptedPassword | Decryption Unauthorized | Decryptor PAKNAOO\GG_IT_SYSADMINS | Expires 05/01/2027 14:36:41
Domain Admins: Administrator
BK01 local Admins | BK01\Administrator | User
BK01 local Admins | PAKNAOO\Domain Admins | Group
Account Operators members: []
LAPS rights Servers OU | NT AUTHORITY\SYSTEM, PAKNAOO\Domain Admins, PAKNAOO\GG_IT_SYSADMINS, PAKNAOO\Enterprise Admins, BUILTIN\Administrators
[+] GG_T0_ADMINS created
[+] OU created
[+] OWNER RIGHTS added
GG_T0_ADMINS members: []
LAPS rights T0 OU | NT AUTHORITY\SYSTEM, PAKNAOO\Domain Admins, PAKNAOO\GG_T0_ADMINS, PAKNAOO\Enterprise Admins, BUILTIN\Administrators
T0-LAPS | ADPasswordEncryptionPrincipal = S-1-5-21-…-1164 (String)
BK01: CN=BK01,OU=Tier0Servers,OU=Computers,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test
BK01 owner: PAKNAOO\Domain Admins
BK01 applied | GPO-SRV-WinRM-Restriction
BK01 applied | GPO-CMP-Inactivity-Lock
BK01 applied | GPO-T0-LAPS
BK01 applied | Default Domain Policy
BK01 applied | GPO-Audit-Policy
BK01 applied | GPO-CMP-SvcBackup-Deny-Logon
LAPS BK01 | Source EncryptedPassword | Decryption Unauthorized | Decryptor PAKNAOO\GG_T0_ADMINS | Expires 11/01/2027 11:59:49 | Updated 12/12/2026 11:59:49
11:59:49 | 10004 | LAPS policy processing succeeded.
11:59:49 | 10020 | LAPS successfully updated the local admin account with the new password.
11:59:49 | 10018 | LAPS successfully updated Active Directory with the new password.
11:59:49 | 10055 | LAPS is using the following domain controller:
11:59:49 | 10014 | LAPS is updating the managed account password due to an Administrator-initiated request.
```

Break-glass read (checks 39–44; status only, no password):

```text
LAPS BK01 (member)        | Decryption Success | Account Administrator
LAPS BK01 (after removal) | Decryption Success
GG_T0_ADMINS members: []
12:01:38 | 4728 | member CN=Administrator,CN=Users,DC=ad,DC=paknaoo,DC=test | group GG_T0_ADMINS | by Administrator
12:01:39 | 4729 | member CN=Administrator,CN=Users,DC=ad,DC=paknaoo,DC=test | group GG_T0_ADMINS | by Administrator
Fresh process | Decryption Success
After 2nd purge | Decryption Success
TGT Start Time: 12/12/2026 12:04:17 (local)
After reset | Decryption Success | Updated 12/12/2026 12:04:17
DC01 (never decrypted there) | Decryption Unauthorized
WKS-001 boot: 12/12/2026 13:08:44
After WKS-001 reboot | Decryption Success | Updated 12/12/2026 12:04:17
```

Kerberos user logon (check 47):

```text
11:29:50 | 4771 | user fiona.grant | status 0x18 | ip ::ffff:10.20.10.101
11:30:00 | 4771 | user fiona.grant | status 0x18 | ip ::ffff:10.20.10.101
11:30:20 | 4768 | user fiona.grant | status 0x0 | ip ::ffff:10.20.10.101
11:30:20 | 4769 | user fiona.grant@AD.PAKNAOO.TEST | svc WKS-002$ | status 0x0 | ip ::ffff:10.20.10.101
11:30:20 | 4769 | user fiona.grant@AD.PAKNAOO.TEST | svc DC01$ | status 0x0 | ip ::ffff:10.20.10.101
11:30:21 | 4769 | user fiona.grant@AD.PAKNAOO.TEST | svc FS01$ | status 0x0 | ip ::ffff:10.20.10.101
11:30:21 | 4769 | user fiona.grant@AD.PAKNAOO.TEST | svc krbtgt | status 0x0 | ip ::ffff:10.20.10.101
LockedOut False | badPwdCount 0 | LastBad 12/12/2026 11:30:00
```

Scheduled jobs (checks 48–51):

```text
LastRun 12/12/2026 09:57:12 | LastResult 0
DC01 boot: 12/12/2026 09:53:40
2026-12-12 09:57:44 Copy to BK01 OK: \\BK01\DCBackup$\Config\2026-12-12_0957
2026-12-12 09:57:44 Last system state: 2026-12-10 09:17:23, due: False
2026-12-12 09:57:44 End. Errors: 0
BK01 boot: 12/12/2026 09:56:49
FS01 | 2026-12-12 10:03:04 | 4624 Type 4 | Proc C:\Windows\System32\svchost.exe | … | Subject FS01$
FS01 | 2026-12-12 10:03:22 | WSB ID 1
FS01 | 2026-12-12 10:04:31 | WSB ID 4
DC01 boot 20:37:49
BK01 boot 20:40:50
FS01 boot 20:41:14
LastRun 12/12/2026 21:30:01 | LastResult 0
2026-12-12 21:30:17 GPO backup OK: 14 GPOs -> C:\Backup\GPO\2026-12-12_2130
2026-12-12 21:30:24 Copy to BK01 OK: \\BK01\DCBackup$\Config\2026-12-12_2130
2026-12-12 21:30:24 Last system state: 2026-12-10 09:17:23, due: False
2026-12-12 21:30:24 End. Errors: 0
```

WKS-001 sleep and the script (checks 52–55):

```text
Power Scheme GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  (Balanced)
    Current AC Power Setting Index: 0x00000384      # STANDBYIDLE, before
    Current AC Power Setting Index: 0x0000012c      # VIDEOIDLE
    Current AC Power Setting Index: 0x00000000      # STANDBYIDLE, after
18-Set-AuditAndTier0.ps1 version 2026-12-12.1 | domain ad.paknaoo.test
--- D-085: OU=Domain Controllers protection
[=] OU=Domain Controllers protected
…   (33 lines [=])
Done. Attention items: 0
PS> Set-ADOrganizationalUnit "OU=Domain Controllers,…" -ProtectedFromAccidentalDeletion $false
PS> C:\Scripts\18-Set-AuditAndTier0.ps1
[+] OU=Domain Controllers protected
…   (everything else [=])
Done. Attention items: 0
```
