# INC009 — Deleted Finance folder restored from Windows Server Backup

| | |
|---|---|
| **Date** | 2026-12-07 (Phase 16) |
| **Type** | Simulated: a user deletion made on purpose, recovered with the lab's real backup |
| **Affected** | `\\FS01\Departments\Finance\INC009_Q4_Reports` and its three files |
| **Impact** | The folder and its reports were missing for Finance users |
| **OSI layer** | Layer 7 — application and data |
| **Related** | [D-078](../docs/decisions.md), [D-079](../docs/decisions.md), [D-081](../docs/decisions.md), [Phase 16 validation](../evidence/phase-16-backup/validation.md), LL-095, LL-102 |

## Issue

A Finance user reports that the folder with the Q4 reports has disappeared from the department drive.

The incident deliberately tests layer 2 of the backup design, Windows Server Backup on BK01 (D-079). Layer 1, Shadow Copies on FS01 (D-078), was tested earlier the same day ([validation](../evidence/phase-16-backup/validation.md), checks 31–33).

## Before

`D:\Shares\Departments\Finance\INC009_Q4_Reports` with `report_1.txt` to `report_3.txt`, created at 08:58:38 ([screenshot](screenshots/INC009_before_finance_folder.png)).

For every item the path, the SHA-256 hash, the owner and the full SDDL were recorded as the reference for the restore. Owner of each item: `BUILTIN\Administrators`. NTFS (`icacls`): inherited entries only — `DL_FS_Finance_RW` (M), `DL_FS_Finance_RO` (RX), SYSTEM (F), Administrators (F).

| Item | SHA-256, first 16 characters |
|---|---|
| `report_1.txt` | `35623335CBB92B2A` |
| `report_2.txt` | `A22A8F05ECDEB5E2` |
| `report_3.txt` | `3D0F3F0A41005776` |

A scheduled backup was then run by setting the schedule a few minutes ahead (LL-095): started at **09:05:03**, result 0; the status marker on BK01 showed the same time.

**The fault:** the folder was deleted with `Remove-Item -Recurse`.

## Symptoms

`Test-Path` returned `False` for the folder on FS01 and through `\\FS01\Departments\Finance`. In Explorer, Finance showed only `fiona_test` ([screenshot](screenshots/INC009_symptom_folder_missing.png)).

## Investigation

- **Which layer:** the shadow copies taken in this phase (07:05:21 and 08:49:28) are older than the folder (08:58:38), so they cannot hold it. The backup on BK01 can.
- **Which version:** the latest backup version that contains the folder is `12/07/2026-09:05`.
- **How to reach it from WKS-001:** in a remote session the backup target is given explicitly, with the `svc-backup` credential (LL-102). The same session type had failed to start a backup from the saved policy (*cannot read the backup destination*).

## OSI layer

Layer 7 — application and data. The network, the share and the permissions were working; the data was gone.

## Root cause

The folder was deleted by a user. In the lab this was simulated.

## Resolution

From WKS-001 through `Invoke-Command` on FS01, as recorded in the build session (`$c` is the `svc-backup` credential):

```text
$bs = Get-WBBackupSet -BackupTarget (New-WBBackupTarget -NetworkPath '\\BK01\Backup$' -Credential $c)   # latest set used
Start-WBFileRecovery -BackupSet $bs -SourcePath 'D:\Shares\Departments\Finance\INC009_Q4_Reports' -Recursive -Option CreateCopyIfExists -Force
```

The folder was restored to its original location with its ACLs. Result: *Completed*.

## Validation

| Check | Command / source | Expected | Result |
|---|---|---|---|
| Content, owner and ACL identical | `Compare-Object $before $after -Property Path, Hash, Owner, Sddl -IncludeEqual` | 4 × `==` (folder and three files) | PASS |
| NTFS entries | `icacls` on the folder | The same four inherited entries | PASS |
| Readable through the share | `Get-Content \\FS01\Departments\Finance\INC009_Q4_Reports\report_1.txt` | The original text | PASS — `INC009 report 1 created 2026-12-07T08:58:38` |
| User view | Explorer — [screenshot](screenshots/INC009_after_restored.png) | Folder and three files, dates 08:58 | PASS |

**Side result:** `Add-WBBackupTarget` had warned that recovery of individual files from *DVDs or other removable media* is not supported. A single folder was recovered from this network target, so that warning does not apply to it.

**Clean-up:** the test folder and `phase16_vss_test.txt` were removed from the user shares after the phase; `Test-Path` `False` for both.

## Follow-up

- **One backup copy only:** each backup to the network share replaces the previous one (D-081). A deletion not noticed before the next 21:00 backup can then be recovered only from Shadow Copies, which sit on the same disk as the data.
- **RPO and RTO:** the backup runs only if the lab is running at 21:00; the note on RPO and RTO for FS01 is part of Phase 17.
- **`svc-backup`:** the restore used the backup account's credential. The account can still log on interactively; its logon hardening is part of Phase 18 (D-080). **Resolved in Phase 18 (2026-12-12):** local and RDP logon denied on every domain machine; the backup still runs (D-088).
