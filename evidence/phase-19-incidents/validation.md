# Phase 19 — Incidents INC003, INC004, INC006, INC010: validation

**Dates:** 2026-12-15, 10:03–11:57 (open checks from Phase 18, baselines, INC003, INC004, INC006, INC010 found); 2026-12-18, 08:01–08:52 (open checks, D-093 and its script, INC010 fixed and validated) · **Validated from:** WKS-001 as `PAKNAOO\Administrator` (elevated, servers through `Invoke-Command`); WKS-002 as `fiona.grant` (own transcript, recorded locally); WKS-001 as `adm-sophie.clarke` through `-Credential` (INC010); FW01 web GUI · **Incidents:** [INC003](../../incidents/INC003-dns-server-wrong-dhcp-option.md), [INC004](../../incidents/INC004-department-drive-folder-renamed.md), [INC006](../../incidents/INC006-gpo-not-applied-computer-read.md), [INC010](../../incidents/INC010-winrm-access-denied-sysadmins.md) · **Script:** [`scripts/19-Set-ServerAdminsGpo.ps1`](../../scripts/19-Set-ServerAdminsGpo.ps1) · **Decisions:** D-093, D-084 update · **Lessons:** LL-113 – LL-117

All times are lab local time (GMT). Domain SIDs are shortened to `S-1-5-21-…`. INC003, INC004 and INC006 were simulated with reversible configuration changes, without snapshots; INC010 is a real finding.

## Checks

### INC003 — DNS failure on a workstation (simulated)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | Baseline | `Get-DnsClientServerAddress`, `Resolve-DnsName`, `net use` on WKS-002; scope options and reservations on DC01 | Working | PASS — DNS 10.20.20.10; `dc01` and an external name resolve; `P:` and `T:` `OK`. Scope 10.20.10.0: 003 10.20.10.254, 006 10.20.20.10, 015 `ad.paknaoo.test`, 051 691200; reservations .100 and .101 without options |
| 2 | Fault | `Set-DhcpServerv4OptionValue -ReservedIP 10.20.10.101` | Option 006 = 10.20.20.11 on .101 only | `-OptionId 6 -Value` refused (*not a valid DNS server*, `WIN32 87`, LL-113); `-DnsServer … -Force` applied; nothing on .100. WKS-002 restarted: boot 10:38:00, lease 10:38:10, DNS 10.20.20.11 |
| 3 | Symptoms | `net use`, `Test-Path T:\`, `Resolve-DnsName`, `gpupdate`, System log on WKS-002 | — | `P:` and `T:` `Disconnected`; `Test-Path T:\` `False`; `dc01` and `fs01` time out; `gpupdate` fails with *lack of network connectivity to a domain controller*; 1129 at 10:40:10 (twice) and 10:50:44 |
| 4 | Layers below DNS | `Test-NetConnection 10.20.20.10 -Port 445`; `Resolve-DnsName … -Server 10.20.20.10` | — | `True`; resolves to 10.20.20.10: the DC and its DNS service work |
| 5 | Where the client sends queries | FW01 Live View, source 10.20.10.101 — [screenshot](../../incidents/screenshots/INC003_fw01_liveview_block_dns.png) | — | UDP to 10.20.20.11:53 blocked by `BLOCK: USERS default deny`, `rulenr 102` |
| 6 | Fix | `Remove-DhcpServerv4OptionValue -ReservedIP 10.20.10.101 -OptionId 6`; restart | Scope value again | PASS — `resv .101 options left: 0`; scope 006 10.20.20.10 |
| 7 | After | `ipconfig /all`, `Resolve-DnsName`, `net use`, `Test-Path`, `gpupdate`, `gpresult` | Working | PASS — lease 10:54:52, DNS 10.20.20.10; `dc01` 10.20.20.10, `fs01` 10.20.20.20; drives `OK`; `True`; user policy updated; `gpresult` 10:56:00 with both GPOs |

### INC004 — Department drive mapped but not working (simulated)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 8 | Baseline | `Drives.xml` of GPO-USR-Drive-Mappings; share and folders on FS01; SDDL of `Finance` saved in a variable | — | `T:` → `\\FS01\Departments\Finance`, action `U`, targeting `GG_FINANCE`; ABE on; six folders; `Finance items: 1`; no open files; SDDL 244 characters, not printed |
| 9 | Fault | `Rename-Item Finance -NewName Finance-2026` on FS01 | ACL unchanged | `SDDL unchanged: True` |
| 10 | Symptoms | `net use`, `Test-Path T:\`, `Get-ChildItem T:\`, Explorer on WKS-002 — [screenshot](../../incidents/screenshots/INC004_wks-002_explorer_missing_t.png) | — | `T:` status `OK`, yet `Test-Path` `False` and *Cannot find path 'T:\'*; no capacity bar in Explorer |
| 11 | Investigation | `gpresult`; `Test-Path` of the UNC path from WKS-001; the user's view of `\\FS01\Departments`; folder list on FS01; `auditpol` | — | Both GPOs applied 11:24:27; `\\FS01\Departments\Finance` `False`; the user sees `Finance-2026`; `LastWriteTime` unchanged (2026-12-07 09:40:03); `Audit File System: No Auditing` — who renamed it cannot be determined |
| 12 | Fix | Rename back | ACL as before | PASS — `Finance items: 1`, `SDDL same as before: True`, UNC path `True` |
| 13 | After | `Test-Path T:\`; after a new sign-in `net use`, write/read/delete, the user's view; Explorer — [screenshot](../../incidents/screenshots/INC004_wks-002_explorer_t_restored.png) | Working | PASS — `True` without signing out; `OK`, `fiona_test.txt`, test file written, read and removed; only `Finance` visible; capacity bar back |

### INC006 — User GPO not applying (simulated)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 14 | Baseline | `Get-GPPermission`, GPO report, registry on WKS-002 | — | Five permission entries (Authenticated Users `GpoApply`); linked to `PAKNAOO/Users`; user version 5/5; five settings; four policy values in `HKCU` |
| 15 | Fault | `GG_FINANCE` `GpoApply`; Authenticated Users `None -Replace` | — | Prompt and `WARNING` referring to KB3163622, confirmed on purpose; `GG_FINANCE` `GpoApply`, no Authenticated Users; version still 5/5 |
| 16 | Symptoms | `gpupdate /force`, System log, `gpresult`, registry | — | `gpupdate` successful; 1503 at 11:40:15; `GPO-USR-Screen-Lock` *Not Applied (Unknown Reason)*; `Key exists: False` (LL-116) |
| 17 | Cause test | `Domain Computers` `GpoRead`, scope kept on `GG_FINANCE`; `gpupdate`, `gpresult`, registry | GPO applies | PASS — both GPOs applied; four values back |
| 18 | Fix and after | Permissions back to the baseline; `gpupdate`, `gpresult`, registry | Baseline | PASS — the five baseline entries; both GPOs applied; four values present |

### INC010 — WinRM access denied for a systems administrator (real) and D-093

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 19 | Authorisation on FS01 (2026-12-15) | `Get-PSSessionConfiguration microsoft.powershell`; local Administrators and Remote Management Users | — | Endpoint allows INTERACTIVE, Administrators, Remote Management Users; Administrators = `FS01\Administrator`, Domain Admins; Remote Management Users empty |
| 20 | Symptom | `Invoke-Command FS01 -Credential` as `adm-sophie.clarke` (member of `GG_IT_SYSADMINS` only) | — | *Access is denied* |
| 21 | Authentication | 4624 and 4625 on FS01; `Microsoft-Windows-WinRM/Operational` errors and warnings | — | Two 4624 type 3 at 11:50:18 — authenticated; no WinRM error or warning entries |
| 22 | Script, first run (2026-12-18) | `19-Set-ServerAdminsGpo.ps1` | GPO built and linked | PASS — `[+]` GPO, GpoStatus, `GptTmpl.inf`, Security CSE, version 0 → 1, link; `[=]` description and both scope guards; `Changes: 6` |
| 23 | Effect on FS01 | `gpupdate`; `Get-LocalGroupMember Administrators`; 4732 | Added, nothing removed | PASS — `FS01\Administrator, PAKNAOO\Domain Admins, PAKNAOO\GG_IT_SYSADMINS`; 4732 at 08:24:48 by `FS01$` |
| 24 | Access after the fix | `Invoke-Command` as `adm-sophie.clarke` to FS01, BK01, DC01 | FS01 only | PASS — FS01 `admin True`; BK01 and DC01 *Access is denied* |
| 25 | Idempotence | Re-run; `Remove-GPLink` then run; re-run | `0`, `1`, `0` changes | PASS — `Changes: 0`; `[+] Link created`, `Changes: 1`; `Changes: 0` |

### Checks carried over from Phase 18

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 26 | DC01-Backup catch-up margin (a) | Boot times; task info; log | Copy to BK01 OK | PASS, risk recorded — 2026-12-15: DC01 10:07:09, BK01 10:08:16, task 10:15:13 (6 min 57 s after BK01); 2026-12-18: DC01 08:02:45, BK01 08:05:35, task 08:05:55 (20 s after BK01). `Copy to BK01 OK` and `Errors: 0` both times (D-084 update) |
| 27 | First automatic System State (b) | Log; state file; task info; `wbadmin get versions`, `get items`; folder on BK01 | AD in the backup | PASS — catch-up on 2026-12-18: `due: True` at 08:06:31, `System state backup OK` and `Errors: 0` at 08:42:40 (36 min); state file `2026-12-18 08:42:40`; `LastResult 0`; one version, `12/18/2026-08:06`, with `AD` (`ntds`), `FRS` (SYSVOL) and `Registry`; one `WindowsImageBackup\DC01` folder on BK01, 2026-12-18 08:07 |
| 28 | Writer lines in the task log (b) | `Select-String` on the 2026-12-18 and 2026-12-10 logs | NTDS and Dhcp Jet Writer | **Not as expected** — 2026-12-18: Dhcp Jet Writer present, NTDS absent; 2026-12-10: neither. The two logs list different writers; content is proven by check 27 instead (LL-117) |
| 29 | Daily volume of D-086 events (c) | 5136, 5137, 5141 on DC01 with a DN under `OU=PAKNAOO`, per day | — | 2026-12-12: 47 × 5136 (`gPLink` 23, `objectClass` 6, `msLAPS-PasswordExpirationTime` 6), 6 × 5137, 5 × 5141 — admin work; nothing on later days to 2026-12-15 (lab off 13–14 December); 2026-12-15, a full working session: `Today OU=PAKNAOO: 0` |
| 30 | LL-110 (d) | `Get-LapsADPassword -Identity BK01` on WKS-001 and on DC01 | — | Still open — WKS-001 `Success` on 2026-12-15 and 2026-12-18 (password last updated 2026-12-12 12:04:17); DC01 `Unauthorized` |
| 31 | FS01 catch-up with D-088 in place (f) | Backup events; 4624 for `svc-backup` | Event 4 | PASS — 2026-12-18: type 4 at 08:16:20; event 1 08:16:32; events 4 and 14 08:17:37; about 10 minutes after FS01 started (08:06:16) |

**Notes**

- **INC003:** the `gpupdate` message names connectivity to a domain controller although TCP 445 to the DC worked (check 4); the cause was name resolution. During the fault `gpresult` reported *Last time Group Policy was applied* at 10:40:10, the time of a failed processing (1129), and still listed both GPOs (LL-115). At 10:50:44 a 1501 (*no changes*) appeared next to a 1129 while `gpupdate` reported failure; not explained.
- **INC003, user's log access:** as `fiona.grant`, `Get-WinEvent -FilterHashtable` on `Microsoft-Windows-GroupPolicy/Operational` returned *No events were found*, while `-LogName` on the same log returned *unauthorized* (LL-114).
- **INC004:** `net use` reported `OK` for a mapping whose folder did not exist. No Group Policy events in System and no `Group Policy*` events in Application at the 11:24 sign-in, although both logs were readable; not explained.
- **INC010:** no error or warning entries in `Microsoft-Windows-WinRM/Operational` for the denied attempt.
- **D-093 scope:** the GPO is linked only to `OU=Servers` (FS01 today). The script refuses the link if `Tier0Servers` were under `OU=Servers`, and reports `[!]` if the GPO is in effect on `OU=Domain Controllers` or `OU=Tier0Servers`.
- **Catch-up start times vary:** DC01-Backup about 8 minutes (2026-12-15) and 3 minutes (2026-12-18) after DC01 started; the FS01 WSB catch-up about 10 minutes after FS01 started (7–9 minutes in Phase 17).
- **D-070 (e):** still open — no computer was joined in Phase 19.
- **WKS-002 transcript:** `\\WKS-002\C$` was not reachable from WKS-001 (`Test-Path` `False`; cause not checked). The transcript was moved through the user's `T:` share instead.
- **Transcript on 2026-12-15:** a pasted prompt (`PS C:\…>`) ran `Get-Process` through its `ps` alias and produced harmless errors around the INC006 cause test; those lines are left out of the output below.
- **Lab state after the phase:** 15 GPOs; FS01 local Administrators `FS01\Administrator`, Domain Admins, `GG_IT_SYSADMINS`; last System State 2026-12-18 08:42:40. Restored to baseline: no option on the 10.20.10.101 reservation, the `Finance` folder name and ACL, the permissions of `GPO-USR-Screen-Lock`.

## Evidence not captured

- The raw transcripts stay in `evidence-raw/`: `phase19_wks-001_2026-12-15.txt` (42,301 B), `phase19_wks-002_2026-12-15.txt` (24,990 B), `phase19_wks-001_2026-12-18.txt` (13,460 B).
- INC003 baseline: the `gpresult` lines with the applied GPOs were not captured on WKS-002 (the output shows only the group list); both GPOs applied is as reported. The Live View screenshot shows entries at 10:47:57–10:48:01; the last entry at 10:51 is as reported.
- The times of the DHCP change and of its removal on DC01 are not in the transcript; the WKS-002 boot and lease times are.
- The SDDL of the Finance folder was compared in memory and never printed.
- No password was displayed: the `adm-sophie.clarke` credential was entered with `Read-Host -AsSecureString` and removed with `Remove-Variable cred`.

## Output

INC003 — fault, symptoms and fix (DC01 from WKS-001; WKS-002 as `fiona.grant`):

```text
PS> Invoke-Command DC01 { Set-DhcpServerv4OptionValue -ReservedIP 10.20.10.101 -OptionId 6 -Value 10.20.20.11; … }
10.20.20.11 is not a valid DNS server.
    + FullyQualifiedErrorId : WIN32 87,Set-DhcpServerv4OptionValue
resv .100 check done
PS> Invoke-Command DC01 { Set-DhcpServerv4OptionValue -ReservedIP 10.20.10.101 -DnsServer 10.20.20.11 -Force; … }
resv .101 opt 6 | 10.20.20.11
resv .100 check done
#   WKS-002, 10:43
Disconnected P:        \\FS01\Company            Microsoft Windows Network
Disconnected T:        \\FS01\Departments\Finance
Ethernet0 | 10.20.20.11
Resolve-DnsName : dc01.AD.PAKNAOO.TEST : This operation returned because the timeout period expired
Resolve-DnsName : fs01.AD.PAKNAOO.TEST : This operation returned because the timeout period expired
RemoteAddress TcpTestSucceeded
10.20.20.10               True
PS> Resolve-DnsName "dc01.$env:USERDNSDOMAIN" -Server 10.20.20.10 | Select-Object Name, IPAddress
dc01.AD.PAKNAOO.TEST 10.20.20.10
    Last time Group Policy was applied: 15/12/2026 at 10:40:10
10:38:00 | boot
   Lease Obtained. . . . . . . . . . : 15 December 2026 10:38:10
   DHCP Server . . . . . . . . . . . : 10.20.20.10
   DNS Servers . . . . . . . . . . . : 10.20.20.11
PS> Test-Path T:\
False
PS> gpupdate /target:user
User Policy could not be updated successfully. The following errors were encountered:
The processing of Group Policy failed because of lack of network connectivity to a domain controller. …
10:40:10 | 1129 | The processing of Group Policy failed because of lack of network connectivity to a domain controller. …
10:40:10 | 1129 | …
10:50:44 | 1129 | …
10:50:44 | 1501 | The Group Policy settings for the user were processed successfully. There were no changes detected since the last successful processing of Group Policy.
PS> Invoke-Command DC01 { Remove-DhcpServerv4OptionValue -ReservedIP 10.20.10.101 -OptionId 6; … }
resv .101 options left: 0
scope opt 6 | 10.20.20.10
#   WKS-002 after the restart
   Lease Obtained. . . . . . . . . . : 15 December 2026 10:54:52
   DNS Servers . . . . . . . . . . . : 10.20.20.10
dc01.AD.PAKNAOO.TEST 10.20.20.10
fs01.AD.PAKNAOO.TEST 10.20.20.20
OK           P:        \\FS01\Company            Microsoft Windows Network
OK           T:        \\FS01\Departments\Finance
User Policy update has completed successfully.
    Last time Group Policy was applied: 15/12/2026 at 10:56:00
        GPO-USR-Screen-Lock
        GPO-USR-Drive-Mappings
```

INC004 — baseline, fault, symptoms and fix:

```text
P: | action U | path \\FS01\Company | ILT
T: | action U | path \\FS01\Departments\Finance | ILT <FilterGroup bool="AND" not="0" name="PAKNAOO\GG_FINANCE" sid="S-1-5-21-…-1104" userContext="1" … />
Share Departments | D:\Shares\Departments | ABE AccessBased
Finance items: 1
open files check done
SDDL before length 244
  dir Finance-2026
SDDL unchanged: True
#   WKS-002, 11:25
OK           T:        \\FS01\Departments\Finance
PS> Test-Path T:\
False
    Last time Group Policy was applied: 15/12/2026 at 11:24:27
        GPO-USR-Screen-Lock
        GPO-USR-Drive-Mappings
dir Finance-2026
Get-ChildItem : Cannot find path 'T:\' because it does not exist.
#   WKS-001 and FS01
PS> Test-Path '\\FS01\Departments\Finance'
False
Finance-2026 | LastWrite 2026-12-07 09:40:03
Audit File System: No Auditing
  dir Finance
Finance items: 1
SDDL same as before: True
PS> Test-Path '\\FS01\Departments\Finance'
True
#   WKS-002 after a new sign-in, 11:34
item fiona_test.txt
INC004 write test
PS> Test-Path T:\INC004_write_test.txt
False
dir Finance
```

INC006 — symptoms (WKS-002; fault, cause test and fix in the incident file):

```text
PS> gpupdate /target:user /force
User Policy update has completed successfully.
>     Applied Group Policy Objects
>         GPO-USR-Drive-Mappings
>     The following GPOs were not applied because they were filtered out
          Local Group Policy
              Filtering:  Not Applied (Empty)
>         GPO-USR-Screen-Lock
              Filtering:  Not Applied (Unknown Reason)
Key exists: False
11:40:15 | System 1503 | The Group Policy settings for the user were processed successfully. New settings from 1 Group Policy objects were detected and applied.
```

INC010 — before, symptom and after:

```text
Endpoint: NT AUTHORITY\INTERACTIVE AccessAllowed, BUILTIN\Administrators AccessAllowed, BUILTIN\Remote Management Users AccessAllowed
Administrators: FS01\Administrator, PAKNAOO\Domain Admins
Remote Management Users:
User | adm-sophie.clarke | Enabled True | Locked False
  group GG_IT_SYSADMINS
ERROR: Connecting to remote server FS01 failed with the following error message : Access is denied. …
11:50:18 | 4624 | user adm-sophie.clarke | type 3
11:50:18 | 4624 | user adm-sophie.clarke | type 3
events check done
#   2026-12-18, after D-093
Administrators: FS01\Administrator, PAKNAOO\Domain Admins, PAKNAOO\GG_IT_SYSADMINS
08:24:48 | 4732 | group Administrators | by FS01$
FS01 | connected as paknaoo\adm-sophie.clarke | admin True
BK01 | ERROR: Connecting to remote server BK01 failed with the following error message : Access is denied. …
DC01 | ERROR: Connecting to remote server DC01 failed with the following error message : Access is denied. …
```

Script tests 2–4:

```text
Done. Changes: 0
PS> Remove-GPLink -Name 'GPO-SRV-Sysadmins-LocalAdmin' -Target "OU=Servers,OU=Computers,OU=PAKNAOO,…" | Out-Null
[+] Link created: OU=Servers,OU=Computers,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test
Done. Changes: 1
Done. Changes: 0
```

Checks carried over from Phase 18:

```text
#   (a) 2026-12-15
DC01 boot 10:07:09
BK01 boot 10:08:16
LastRun 15/12/2026 10:15:13 | LastResult 0
2026-12-15 10:16:18 Copy to BK01 OK: \\BK01\DCBackup$\Config\2026-12-15_1015
2026-12-15 10:16:18 End. Errors: 0
#   (a, b) 2026-12-18
DC01 boot 08:02:45
BK01 boot 08:05:35
LastRun 18/12/2026 08:05:55 | LastResult 267009          # task still running
2026-12-18 08:06:31 Copy to BK01 OK: \\BK01\DCBackup$\Config\2026-12-18_0805
2026-12-18 08:06:31 Last system state: 2026-12-10 09:17:23, due: True
2026-12-18 08:06:31 System state backup start
State file: 2026-12-18 08:42:40
2026-12-18 08:42:40   wbadmin: The backup of files reported by 'Dhcp Jet Writer' is complete.
2026-12-18 08:42:40 System state backup OK
2026-12-18 08:42:40 End. Errors: 0
LastResult 0
E:\DCBackup\WindowsImageBackup\DC01 | 2026-12-18 08:07
Versions in catalog: 1
Last version: 12/18/2026-08:06
Application = FRS
Application = AD
Component = ntds (C:_WINDOWS_NTDS\ntds)
Application = Registry
#   (c)
2026-12-12 | 5136 | 47
2026-12-12 | 5137 | 6
2026-12-12 | 5141 | 5
Today OU=PAKNAOO: 0                                      # 2026-12-15
#   (d)
WKS-001 | Decryption Success | Updated 12/12/2026 12:04:17
DC01 | Decryption Unauthorized
#   (f) 2026-12-18
08:16:32 | WSB 1
08:17:37 | WSB 4
08:17:37 | WSB 14
08:16:20 | 4624 svc-backup | type 4
```
