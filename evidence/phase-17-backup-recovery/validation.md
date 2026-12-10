# Phase 17 — DC01 backups, FW01 restore test and INC011: validation

**Dates:** 2026-12-09 (sessions 1–2: FS01 catch-up failure, SERVERS rule, `DCBackup$` on BK01, double hop, first System State backup), 2026-12-10 (sessions 3–5: DHCP and GPO backup, start-up order, backup automation, FW01 restore test, INC011, AD recovery settings) · **Validated from:** WKS-001 as `PAKNAOO\Administrator` (elevated, servers through `Invoke-Command`); ADUC on WKS-001 as `adm-ewan.campbell` (`runas`); WKS-002 as `fiona.grant` and as its local `wksadmin`; FW01 web GUI · **Incident:** [INC011](../../incidents/INC011-kerberos-time-skew.md) · **Script:** [`scripts/17-Start-DC01Backup.ps1`](../../scripts/17-Start-DC01Backup.ps1) · **Decisions:** D-082 – D-084 · **Lessons:** LL-103 – LL-107

All times are lab local time (GMT).

## Checks

### FS01 catch-up backup at start-up (D-083, LL-103)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | Last FS01 backup at the start of 2026-12-09 | `Get-WBSummary`, `Get-WBJob -Previous 3`, `Microsoft-Windows-Backup` log on FS01 | Last backup successful | FAIL — event 19 at 09:00:41, `0x80780071` *The remote shared folder does not exist*; last success still 2026-12-07 09:05:03 |
| 2 | Start times | `LastBootUpTime` on FS01 and BK01; FS01 backup task info | — | FS01 started 08:52:47; the WSB task (`StartWhenAvailable True`, trigger 21:00) ran at 09:00:03, `LastResult 0xFFFFFFFD`; BK01 started only at 09:02:02. The catch-up ran before its target was up |
| 3 | No marker after a failed backup | `\paknaoo\FS01-BackupStatusMarker` task info | Not run | PASS — last run 2026-12-07 09:06:46: the marker is written only after event 4 (D-077) |
| 4 | Catch-up with the new start order (2026-12-10) | `LastBootUpTime`; backup events; `Get-WBSummary`; marker task; marker file on BK01 | Events 1 → 4 → 14, marker updated | PASS — BK01 08:16:08, FS01 08:16:46; event 1 08:25:51, events 4 and 14 08:27:09; `LastResultHR 0x00000000`; marker task 08:27:40, result 0; `FS01_backup_status.json` 08:27:47 |

### FW01: DC01 → BK01 SMB (D-082)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 5 | Path closed before the rule | `Test-NetConnection BK01 -Port 445` on DC01; Live View, destination 10.20.30.10, action block — [screenshot](screenshots/phase17_fw01_liveview_dc01_bk01_before.png) | `False`, logged block | PASS — `TcpTestSucceeded False`; 10.20.20.10 → 10.20.30.10:445 blocked 09:16:39–09:16:54 by `BLOCK: SERVERS default deny`, `rulenr 104` |
| 6 | New SERVERS rule | Firewall → Rules → SERVERS, [before](screenshots/phase17_fw01_rules_servers_before.png) and [after](screenshots/phase17_fw01_rules_servers_after.png) | `H_DC01` → `H_BK01` TCP 445 above the block | PASS — *DC01 to BK01: SMB system state backup*, `microsoft-ds`, directly above `BLOCK: SERVERS default deny`; 19 → 20 entries. Logging is on for this rule (Notes) |
| 7 | New rule works | Same test on DC01 | `True` | PASS |
| 8 | Negative test | `Test-NetConnection BK01 -Port 5985` on DC01; Live View — [screenshot](screenshots/phase17_fw01_liveview_dc01_bk01_5985_blocked.png) | `False`, logged block | PASS — `False`; blocked 10:14:25–10:14:40, `dstport 5985`, `rulenr 105` (104 before the new rule was inserted) |
| 9 | Regression | `Test-NetConnection BK01 -Port 445` on FS01 | `True` | PASS |
| 10 | Passes logged under the new rule | Live View, label contains *DC01 to BK01* — [screenshot](screenshots/phase17_fw01_liveview_dc01_bk01_pass.png) | Backup traffic visible | PASS — five passes; the three at 10:34:52 are the backup. 10:14:21 is the port test (check 7) and 10:24:46 the double-hop test (check 14), as reported |

### BK01: `DCBackup$` share (D-082, D-076)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 11 | NTFS on `E:\DCBackup` | `icacls` | SYSTEM F, Administrators F, `DC01$` M; nothing inherited; no owner entry | PASS — three entries, none `(I)`. Administrators removed with `/remove:g` before `/grant:r` (LL-090) |
| 12 | Share | `Get-SmbShare`, `Get-SmbShareAccess` | Administrators Full, `DC01$` Change, `EncryptData True` | PASS — no other entries |
| 13 | Windows Server Backup on DC01 | `Install-WindowsFeature Windows-Server-Backup` | Installed, no restart | PASS — `Available` → `Installed`, `RestartNeeded No` |

### WinRM double hop (LL-104)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 14 | Access to `\\BK01\DCBackup$` from a WinRM session on DC01 | `whoami`, `klist`, `Test-Path`, `Get-ChildItem` in `Invoke-Command DC01` | — (test) | Works: `paknaoo\administrator` with one cached ticket, `krbtgt/AD.PAKNAOO.TEST`, flags `forwardable forwarded`; `Test-Path True`, listing OK |
| 15 | Delegation settings | `Get-ADComputer -Filter * -Properties TrustedForDelegation, TrustedToAuthForDelegation` | — | Only DC01 `TrustedForDelegation True` (the default for a DC); BK01, FS01, WKS-001, WKS-002 `False`; none trusted to authenticate for delegation |

### DC01 System State backup (D-082)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 16 | `C:\Scripts` on DC01 and first task | `icacls`; `Get-ScheduledTask` | SYSTEM and Administrators only; task as SYSTEM, manual | PASS — `C:\Scripts` two entries, none inherited; `C:\Scripts\Logs` inherits them. Task `\paknaoo\DC01-SystemStateBackup` (script version 2026-12-09.1), SYSTEM. The first count showed 1 trigger; `Measure-Object` showed 0 (LL-107) |
| 17 | First System State backup | Task started by hand; `Microsoft-Windows-Backup` events; task info; wbadmin log | Events 1 → 4 → 14; result 0 | PASS — task 10:34:28; event 1 10:34:39, events 4 and 14 11:02:32 (about 28 minutes); `LastResult 0` (`0x00041301` while running). The log lists the NTDS, Dhcp Jet Writer and DFS Replication writers as complete |
| 18 | Backup content | `wbadmin get versions`, `wbadmin get items` | AD, Registry, SYSVOL | PASS — version `12/09/2026-10:34`, *Can recover: Volume(s), File(s), Application(s), System State*; applications `AD` (component `ntds`), `Registry`, `FRS` (SYSVOL) |
| 19 | Size and writer on BK01 | File sizes, owners and `icacls` under `E:\DCBackup` | Owner `DC01$` | PASS — 10.1 GB; 21 files and `WindowsImageBackup` owned by `PAKNAOO\DC01$`; `WindowsImageBackup` inherits the three entries of `E:\DCBackup`; 69.7 GB free on `E:`. The first owner query returned blank rows (LL-107) |

### DHCP and GPO backup (D-084)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 20 | `C:\Backup` on DC01 | `icacls` | SYSTEM and Administrators only | PASS — two entries, none inherited; subfolders inherit them |
| 21 | DHCP export complete | `Export-DhcpServer -Leases`; counts with `Select-Xml` against the live server | Equal | PASS — live 1 scope / 2 reservations / 2 leases = export; 34,751 B. Built-in DHCP database backup: `C:\WINDOWS\system32\dhcp\backup`, every 60 minutes |
| 22 | GPO backup complete | `Backup-GPO -All` against `Get-GPO -All` | Equal | PASS — 11 / 11, 0 name differences, 11 folders, `manifest.xml` present, 427 KB |
| 23 | GPO restore | `Import-GPO` of GPO-USR-Screen-Lock into `TEST-RESTORE-Screen-Lock`; `ExtensionData` of both XML reports compared with `-ceq` | Settings identical, no links, original unchanged | PASS — user settings equal (5510 / 5510 characters), computer settings equal (both empty), 0 links; original still modified 2026-10-27 12:54:02 |
| 24 | Test GPO removed | `Remove-GPO`; `Get-GPO` | 11 GPOs | PASS — test GPO gone, 11 GPOs |

### DC01 backup automation (D-084)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 25 | Script and task | Parser check; state file; `Get-ScheduledTask -TaskPath '\paknaoo\'` | 0 parse errors; one task as SYSTEM | PASS — `Start-DC01Backup.ps1` version 2026-12-10.1, 0 parse errors; state file set to the last success, `2026-12-09 11:02:32`; old task and script removed; `\paknaoo\DC01-Backup` Ready, SYSTEM, `StartWhenAvailable True` |
| 26 | Trigger format | `Triggers[0].StartBoundary` | Local time without an offset, like the FS01 triggers | PASS after a fix — `New-ScheduledTaskTrigger` stored `2026-12-10T21:30:00+00:00`; reset to `2026-12-10T21:30:00` (LL-107) |
| 27 | Run without System State | Task started by hand; log; task info | `due: False`, `Errors: 0` | PASS — 08:38:50, `LastResult 0`; log: GPO 11, DHCP 34751 B, copy to BK01, retention, `Last system state: 2026-12-09 11:02:32, due: False`, `Errors: 0` |
| 28 | Copy on BK01 | `E:\DCBackup\Config\<stamp>` | GPO set, DHCP file, owner `DC01$` | PASS — `2026-12-10_0838`: 11 GPO folders, `manifest.xml`, one DHCP file; 64 files owned by `PAKNAOO\DC01$` |
| 29 | Age rule | State file set to `2026-12-01 00:00:00`; task started by hand | `due: True`, System State runs, `Errors: 0` | PASS — task 08:40:48; System State 08:41:03 → 09:17:23 (about 36 minutes); `LastResult 0`; state file updated to `2026-12-10 09:17:23` |
| 30 | Copies kept on the share | Folders and size on BK01; `wbadmin get versions` | — | One copy: the 2026-12-09 folder was replaced by `Backup 2026-12-10 084114`; one version, `12/10/2026-08:41`; 10.4 GB; 21 files owned by `DC01$`; 69.4 GB free. As for FS01 (D-081) |
| 31 | Content of the second backup | `wbadmin get items … \| Select-String` | AD, Registry, SYSVOL | PASS — `FRS`, `AD` (`ntds`), `Registry`; the first attempt printed blank lines, the second used `.Line` (LL-107) |
| 32 | Log of version .1 | `C:\Scripts\Logs\DC01Backup_*.log` against the 2026-12-09 wbadmin log | Writer lines kept | FAIL — no NTDS, Dhcp Jet Writer or DFS Replication lines; the 2026-12-09 log has them. Fixed in version .2 (LL-107) |
| 33 | Log filter of version .2 | Parser check; filter run on five sample lines | Progress lines dropped, writer lines kept | PASS on the sample — returns the NTDS line and the summary line only; 0 parse errors. Not yet seen in a real System State run (open) |
| 34 | DC01 memory | `Win32_OperatingSystem` on DC01, FS01, BK01 | — | During System State: DC01 0.4 GB free of 2.0 GB (22 %), commit 2.0 / 2.7 GB; after it: 0.8 GB free (38 %). FS01 56 %, BK01 53 % free |

### FW01 configuration backup and restore

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 35 | Baseline | Seven tests from WKS-001 (Output) | FS01 → BK01:445, DC01 → BK01:445, WinRM to three servers, internal DNS, external DNS through DC01 `True`; DC01 → BK01:5985 and DNS to 8.8.8.8 `False` | PASS |
| 36 | Encrypted export | File header and hash on the host | Not plain XML | PASS (as reported) — `---- BEGIN config.xml ----`, `Cipher: AES-256-CBC`; 143,605 B; SHA-256 `41A3FFBC7DA593051026BC35961CD6F9CBAFF090BF70BB5AB7A5BF56F9E4F418`. The file stays on the host, outside the repository |
| 37 | Restore replaces the configuration | Test alias `ZZ_RESTORE_TEST` (192.0.2.1) created after the export; restore; aliases — [after](screenshots/phase17_fw01_alias_after_restore.png); System → Configuration → History — [diff](screenshots/phase17_fw01_config_history_after_restore.png) | Alias gone | PASS — alias list without it (20 entries); history diff between 09:43:54 (`/api/firewall/alias/set`) and 09:55:13 (`/diag_backup.php`) removes the alias block |
| 38 | Reboot | Dashboard uptime | Minutes | PASS (as reported) — 6:49 at about 10:02; 3:16 at about 10:12 |
| 39 | Services after each restore | The same seven tests | Identical to the baseline | PASS — identical after the restore at 09:55 and after the one at 10:08 |
| 40 | Outage, first attempt | `Test-NetConnection DC01 -Port 5985` in a loop | — | Not usable: printed 28 s and 31 s from 09:55:18. `Test-NetConnection` waits about 20 s before returning `False` (LL-105). A second loop from 09:58:35 was stopped by hand (*The pipeline has been stopped*); its figure is not a measurement |
| 41 | Outage, second restore | TCP connect to 10.20.20.10:5985 with a 1 s timeout every ~1.5 s, started before *Restore* was clicked | Measured | PASS — start 10:08:31, down 10:08:51, up 10:09:13: **22 s** without traffic; about one minute from the click to normal (as reported) |

### AD recovery settings

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 42 | AD Recycle Bin | `Get-ADOptionalFeature 'Recycle Bin Feature'` | — | Disabled (`EnabledScopes` empty). Decision moved to Phase 18 |
| 43 | Protection from accidental deletion | `Get-ADOrganizationalUnit -Properties ProtectedFromAccidentalDeletion` | — | All 17 OUs under `OU=PAKNAOO` `True`; the built-in `OU=Domain Controllers` `False` |

### INC011 and Kerberos audit

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 44 | INC011 — WKS-002 clock 30 minutes ahead | Before → fault → symptom → fix → validation | — | PASS — [INC011](../../incidents/INC011-kerberos-time-skew.md). The user was not affected; DC01 logged the skew (LL-106) |
| 45 | Kerberos audit on DC01 | `auditpol /get /subcategory:"Kerberos Authentication Service"` | Success and Failure | PASS |
| 46 | Kerberos tolerance | `secedit /export /areas SECURITYPOLICY` on DC01 | Default | PASS — `MaxClockSkew = 5`, `MaxTicketAge = 10`, `MaxServiceAge = 600`; temporary export removed |
| 47 | Windows LAPS after use | `Reset-LapsPassword` on WKS-002; `msLAPS-PasswordExpirationTime` | New expiry | PASS — reset requested 11:02:10; expiry 2027-01-09 11:02 (before: 2027-01-03 09:40, as reported) |

**Notes**

- **First System State design, replaced:** on 2026-12-09 the backup ran from `\paknaoo\DC01-SystemStateBackup` with no trigger and a one-line script. On 2026-12-10 both were replaced by `Start-DC01Backup.ps1` and `\paknaoo\DC01-Backup` (D-084). The deployed version 2026-12-10.2 is in the repository.
- **Logging on the new SERVERS rule:** the DC01 → BK01 rule logs its passes, unlike the FS01 → BK01 rule; it was left on as evidence for this phase (open).
- **Double hop (check 14):** a forwarded TGT on DC01 means every administrator who connects to the DC leaves a TGT there. Acceptable on a Tier 0 server; member servers must not get unconstrained delegation (LL-104). LL-102 is consistent with this, but its cause is still not proven.
- **BK01 as Tier 0:** the System State backup contains the AD database (check 18), so anyone with administrative rights on BK01 can read it: Domain Admins and, through `GPO-SRV-LAPS`, `GG_IT_SYSADMINS` (D-082). Mitigation in Phase 18.
- **wbadmin message on 2026-12-10:** *Windows Server Backup is updating the existing backup to remove files that have been deleted from your server since the last backup*, repeated. Not investigated.
- **`FRS` label:** `wbadmin get items` labels SYSVOL as `FRS`, while the 2026-12-09 log names the DFS Replication service writer. Not investigated.
- **Restore options (as reported):** areas *All*, reboot on, *Exclude console settings* on, *Flush local history* off (keeps the record of who changed what), encrypted file. A VMware snapshot of FW01 was taken as a safety net and deleted after validation. The [Snapshot Manager](screenshots/phase17_fw01_snapshot_manager.png), saved before the restore test, shows one older snapshot, *Snapshot 1*, from after installation: reverting it would remove the configuration of Phases 02–17 (Phase 20 housekeeping).
- **Restore diff (check 37):** besides removing the alias, the restore added empty `<secondaryconsole/>` and `<serialusb/>` elements, despite *Exclude console settings*. Not explained.
- **UDP 443 from FS01:** the Live View list in check 5 also shows UDP from 10.20.20.20 to BK01 blocked at 09:00:21–09:00:28, during the failed catch-up while BK01 was off. Port 443 and 1228 B are as reported; SMB over QUIC is a hypothesis, not verified.
- **Catch-up delay:** the WSB catch-up started about 7 minutes (2026-12-09) and 9 minutes (2026-12-10) after FS01 started. Not explained.
- **Clock at session start:** WKS-001 to DC01 −0.53 s on 2026-12-09 and −0.03 s on 2026-12-10 (`w32tm /stripchart`).
- **Side finding:** two 4771 events with status `0x18` (bad password) for `Administrator` from WKS-001 at 10:27:01 and 10:37:53 on 2026-12-10 were typing mistakes (as reported), below the lockout threshold. Useful for audit verification in Phase 18.
- **WKS-002 licence** (2026-12-10, screenshots in INC011): expires 2027-03-03 22:49:07, two rearms left. BK01 not yet measured.
- **Transcripts:** each day's transcript was restarted once with `Start-Transcript -Append` to the same file; the reason is not recorded. The DC01 → BK01 test of check 5 was recorded just before the restart on 2026-12-09.

## Evidence not captured

- The raw transcripts (`phase17_wks-001_2026-12-09.txt`, 41,174 B; `phase17_wks-001_2026-12-10.txt`, 39,231 B) stay in `evidence-raw/`; trimmed extracts are below.
- The FW01 export (header, size, hash), the uptime readings, the restore options, the safety snapshot and the time from click to normal are recorded as reported: the FW01 GUI and the host are outside the transcript.
- No screenshot of the UDP 443 entries alone; the optional Live View screenshot was not selected.
- The attribution of the 10:14:21 and 10:24:46 passes in check 10 to the port test and the double-hop test is as reported.
- The WKS-002 events of INC011 (Kernel-General ID 1, Time-Service ID 35 and 37) and `klist tgt` during the fault are as reported.
- The Windows LAPS password read in ADUC by `adm-ewan.campbell` is not captured: the password is never shown.
- The System State backups, the DHCP exports, the GPO backups and the backup logs stay on DC01 and BK01; the OPNsense export stays on the host.

## Output

FS01 catch-up failure (2026-12-09, prompts shortened):

```text
PS> Invoke-Command FS01 { '0x{0:X8}' -f (Get-WBSummary).LastBackupResultHR; Get-WBJob -Previous 3 | … ; Get-WinEvent … }
0x80780071
JobType          : Backup
StartTime        : 09/12/2026 09:00
JobState         : Completed
HResult          : 80780071
ErrorDescription : The remote shared folder does not exist.
…
TimeCreated      : 09/12/2026 09:00:41
Id               : 19
LevelDisplayName : Error
Message          : The backup operation attempted at '2026-12-09T09:00:41.357722300Z' has failed to start, error code
                   '0x80780071' ('The remote shared folder does not exist.'). …
PS> Invoke-Command FS01 { 'FS01 boot: {0}' -f (Get-CimInstance Win32_OperatingSystem).LastBootUpTime; … }
FS01 boot: 09/12/2026 08:52:47
Task               : \Microsoft\Windows\Backup\Microsoft-Windows-WindowsBackup
StartWhenAvailable : True
Triggers           : MSFT_TaskDailyTrigger 2026-12-07T21:00:00
LastRun            : 09/12/2026 09:00:03
LastResult         : 0xFFFFFFFD
Task               : \paknaoo\FS01-BackupStatusMarker
LastRun            : 07/12/2026 09:06:46
PS> Invoke-Command BK01 { 'BK01 boot: {0}' -f (Get-CimInstance Win32_OperatingSystem).LastBootUpTime }
BK01 boot: 09/12/2026 09:02:02
```

The same after the new start order (2026-12-10):

```text
BK01 boot: 10/12/2026 08:16:08
Marker: FS01_backup_status.json  10/12/2026 08:27:47
FS01 boot: 10/12/2026 08:16:46
Event 10/12/2026 08:25:51  ID 1  Information
Event 10/12/2026 08:27:09  ID 4  Information
Event 10/12/2026 08:27:09  ID 14  Information
WB: LastSuccess 10/12/2026 08:25:51 | LastResultHR 0x00000000 | Next 10/12/2026 21:00:00
Marker task: LastRun 10/12/2026 08:27:40 | LastResult 0x00000000
```

Port tests from DC01 and FS01 (checks 5, 7–9):

```text
PS> Invoke-Command DC01 { Test-NetConnection BK01 -Port 445 … }          # before the rule
RemoteAddress    : 10.20.30.10
TcpTestSucceeded : False
PS> Invoke-Command DC01 { Test-NetConnection BK01 -Port 445 …; Test-NetConnection BK01 -Port 5985 … }   # after
RemoteAddress    : 10.20.30.10   RemotePort : 445    TcpTestSucceeded : True
RemoteAddress    : 10.20.30.10   RemotePort : 5985   TcpTestSucceeded : False
PS> Invoke-Command FS01 { Test-NetConnection BK01 -Port 445 … }
RemoteAddress    : 10.20.30.10   RemotePort : 445    TcpTestSucceeded : True
```

`DCBackup$` on BK01 (checks 11–12):

```text
E:\DCBackup PAKNAOO\DC01$:(OI)(CI)(M)
            BUILTIN\Administrators:(OI)(CI)(F)
            NT AUTHORITY\SYSTEM:(OI)(CI)(F)
Name : DCBackup$   Path : E:\DCBackup   EncryptData : True
AccountName : BUILTIN\Administrators   AccessControlType : Allow   AccessRight : Full
AccountName : PAKNAOO\DC01$            AccessControlType : Allow   AccessRight : Change
```

Double hop and delegation (checks 14–15):

```text
PS> Invoke-Command DC01 { whoami; klist; 'Test-Path: {0}' -f (Test-Path '\\BK01\DCBackup$'); … }
paknaoo\administrator
Cached Tickets: (1)
#0>  Client: Administrator @ AD.PAKNAOO.TEST
     Server: krbtgt/AD.PAKNAOO.TEST @ AD.PAKNAOO.TEST
     Ticket Flags 0x60a10000 -> forwardable forwarded renewable pre_authent name_canonicalize
Test-Path: True
Listing: OK
PS> Get-ADComputer -Filter * -Properties TrustedForDelegation, TrustedToAuthForDelegation | …
Name    TrustedForDelegation TrustedToAuthForDelegation
BK01                   False                      False
DC01                    True                      False
FS01                   False                      False
WKS-001                False                      False
WKS-002                False                      False
```

First System State backup (checks 17–19):

```text
Ready | LastRun 09/12/2026 10:34:28 | LastResult 0x00000000
TimeCreated : 09/12/2026 10:34:39   Id : 1
TimeCreated : 09/12/2026 11:02:32   Id : 4
TimeCreated : 09/12/2026 11:02:32   Id : 14
#   wbadmin log, progress lines removed:
Starting to back up the system state [09/12/2026 10:34]...
This will back up the system state from volume(s) (EFI System Partition),(C:),(\\?\Volume{…}\) to \\BK01\DCBackup$.
The backup of files reported by 'System Writer' is complete.
The backup of files reported by 'Dhcp Jet Writer' is complete.
The backup of files reported by 'DFS Replication service writer' is complete.
The backup of files reported by 'NTDS' is complete.
The backup operation successfully completed.
PS> Invoke-Command DC01 { wbadmin get versions …; wbadmin get items … }
Backup time: 09/12/2026 10:34
Backup location: Network Share labeled \\BK01\DCBackup$
Version identifier: 12/09/2026-10:34
Can recover: Volume(s), File(s), Application(s), System State
Application = FRS
Component = 466DABF2-…-E9097E1A2E5B (SYSVOL\466DABF2-…-E9097E1A2E5B)
Application = AD
Component = ntds (C:_WINDOWS_NTDS\ntds)
Application = Registry
Component = Registry (\Registry)
PS> Invoke-Command BK01 { … }
10.1 GB
Owner PAKNAOO\DC01$ : 21 files
Folder owner: PAKNAOO\DC01$
Free on E: 69.7 GB
E:\DCBackup\WindowsImageBackup PAKNAOO\DC01$:(I)(OI)(CI)(M)
                               BUILTIN\Administrators:(I)(OI)(CI)(F)
                               NT AUTHORITY\SYSTEM:(I)(OI)(CI)(F)
```

DHCP export, GPO backup and restore test (checks 21–24):

```text
Live   : scopes 1, reservations 2, leases 2
Export : scopes 1, reservations 2, leases 2
File   : C:\Backup\DHCP\dhcp_export_2026-12-10_0819.xml (34,751 B)
Live GPOs: 11 | Backed up: 11
Name differences: 0
Backup folders: 11
manifest.xml: True
Size: 427 KB
User settings     : equal True (length 5510 / 5510)
Computer settings : equal True (length 0 / 0)
Test GPO links    : 0
Original modified : 27/10/2026 12:54:02
Test GPO exists: False
GPO count: 11
```

Backup task, run without System State (checks 25–28):

```text
\paknaoo\DC01-Backup | Ready | RunAs SYSTEM | StartWhenAvailable True | Trigger 2026-12-10T21:30:00+00:00
Trigger: 2026-12-10T21:30:00
LastRun 10/12/2026 08:38:50 | LastResult 0
2026-12-10 08:38:51 Start. IncludeSystemState=False
2026-12-10 08:39:07 GPO backup OK: 11 GPOs -> C:\Backup\GPO\2026-12-10_0838
2026-12-10 08:39:10 DHCP export OK: C:\Backup\DHCP\dhcp_export_2026-12-10_0838.xml (34751 B)
2026-12-10 08:39:12 Copy to BK01 OK: \\BK01\DCBackup$\Config\2026-12-10_0838
2026-12-10 08:39:12 Retention OK: keep 7
2026-12-10 08:39:13 Last system state: 2026-12-09 11:02:32, due: False
2026-12-10 08:39:13 End. Errors: 0
Latest: E:\DCBackup\Config\2026-12-10_0838
GPO folders: 11
manifest.xml: True
DHCP files: dhcp_export_2026-12-10_0838.xml
Owner PAKNAOO\DC01$ : 64 files
```

Age rule and the second System State backup (checks 29–32):

```text
LastRun 10/12/2026 08:40:48 | LastResult 0
State file: 2026-12-10 09:17:23
2026-12-10 08:41:03 Last system state: 2026-12-01 00:00:00, due: True
2026-12-10 08:41:03 System state backup start
2026-12-10 09:17:23   wbadmin: The backup of files reported by 'System Writer' is complete.
2026-12-10 09:17:23   wbadmin: The backup of files reported by 'WMI Writer' is complete.
2026-12-10 09:17:23   wbadmin: The backup of files reported by 'Registry Writer' is complete.
2026-12-10 09:17:23   wbadmin: The backup operation successfully completed.
2026-12-10 09:17:23 System state backup OK
2026-12-10 09:17:23 End. Errors: 0
#   no NTDS, Dhcp Jet Writer or DFS Replication lines in version .1 (check 32)
Version identifier: 12/10/2026-08:41
Dir: Backup 2026-12-10 084114  10/12/2026 09:17:10
Dir: Catalog  10/12/2026 09:17:17
Dir: SPPMetadataCache  09/12/2026 11:02:24
Size: 10.4 GB
Owner PAKNAOO\DC01$ : 21 files
Free on E: 69.4 GB
```

Filter of version .2 on sample lines (check 33):

```text
PS> $sample = @("Overall progress: 97%.", "Overall progress: 98%.`rThe backup of files reported by 'NTDS' is complete.",
                "Currently backing up files reported by 'System Writer'...", "Found (1664) files.", "The backup operation successfully completed.")
PS> $sample | ForEach-Object { "$_" -split "`r" } | Where-Object { $_.Trim() -and $_ -notmatch '^\s*(Overall progress: …)\s*$' }
The backup of files reported by 'NTDS' is complete.
The backup operation successfully completed.
```

Memory (check 34):

```text
FS01     RAM 2.0 GB | free 1.1 GB (56%) | commit 0.9 / 2.5 GB
BK01     RAM 2.0 GB | free 1.1 GB (53%) | commit 0.9 / 3.1 GB
DC01     RAM 2.0 GB | free 0.4 GB (22%) | commit 2.0 / 2.7 GB      # during System State
DC01     RAM 2.0 GB | free 0.8 GB (38%) | commit 1.6 / 2.7 GB      # after
```

FW01 restore: connectivity tests and outage (checks 35, 39–41):

```text
FS01 -> BK01:445      True
DC01 -> BK01:445      True
DC01 -> BK01:5985     False (expect False)
WinRM DC01/FS01/BK01  True/True/True
DNS internal          True
DNS external (via DC) True
DNS via 8.8.8.8       False (expect False)
#   first attempt, Test-NetConnection loop (not usable, LL-105)
Restore clicked ~09:55:18 | traffic lost after 28 s | back after 31 s total
#   second restore, TCP connect with a 1 s timeout
PS> function Test-Port($h, $p) { $c = [Net.Sockets.TcpClient]::new(); try { $c.ConnectAsync($h, $p).Wait(1000) -and $c.Connected } catch { $false } finally { $c.Dispose() } }
Start 10:08:31 | down 10:08:51 | up 10:09:13 | outage 22 s
```

AD recovery settings (checks 42–43):

```text
Recycle Bin enabled: False
True   OU=Admin Accounts,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test
…      (16 more OUs under OU=PAKNAOO, all True)
False  OU=Domain Controllers,DC=ad,DC=paknaoo,DC=test
```

Kerberos settings and events on DC01 (checks 45–46; INC011):

```text
Kerberos Authentication Service         Success and Failure
MaxTicketAge = 10
MaxServiceAge = 600
MaxClockSkew = 5
10:51:19 ID 4769 user  svc  status 0x25 ip ::ffff:10.20.10.101
10:49:29 ID 4769 user  svc  status 0x25 ip ::ffff:10.20.10.101
10:37:53 ID 4771 user Administrator svc krbtgt/PAKNAOO status 0x18 ip ::ffff:10.20.10.100
10:27:01 ID 4771 user Administrator svc krbtgt/PAKNAOO status 0x18 ip ::ffff:10.20.10.100
PS> $c = Get-ADComputer WKS-002 -Properties 'msLAPS-PasswordExpirationTime'; …
LAPS expires: 2027-01-09 11:02
```
