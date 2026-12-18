# INC004 — Department drive mapped but not working

| | |
|---|---|
| **Date** | 2026-12-15 (Phase 19) |
| **Type** | Simulated: the Finance folder renamed on the file server |
| **Affected** | Finance users (tested with `fiona.grant` on WKS-002) |
| **Impact** | `T:` still shown and reported `OK`, but it could not be opened; no data lost |
| **OSI layer** | Layer 7 — the target path of a Group Policy Preferences drive mapping |
| **Related** | [Phase 19 validation](../evidence/phase-19-incidents/validation.md), [INC005](INC005-share-permission-read-only.md) (same audit limitation), [D-046](../docs/decisions.md), [D-047](../docs/decisions.md) |

## Issue

A Finance user sees the `T:` drive, but it does not open. **The fault was simulated.**

## Before

- `GPO-USR-Drive-Mappings`: every item uses action `U` (Update). `T:` → `\\FS01\Departments\Finance` with item-level targeting on `GG_FINANCE` (user context; `sid="S-1-5-21-…-1104"`). User version 28 in AD and in SYSVOL.
- FS01: share `Departments` → `D:\Shares\Departments`, access-based enumeration on; six department folders; `Finance` holds 1 item; no open files in it.
- The SDDL of the Finance folder (244 characters) was saved in a variable on WKS-001 for an exact comparison later; it was not printed, because it contains domain SIDs.

## The fault

`fiona.grant` signed out. On FS01 the folder was renamed in a simulated "tidy-up":

```text
PS> Invoke-Command FS01 { Rename-Item "$root\Finance" -NewName 'Finance-2026'; … }
  dir Finance-2026
  dir HR
  …
SDDL unchanged: True
```

## Symptoms

`fiona.grant` signed in at 11:24; checks at 11:25:

- `net use`: `T:` → `\\FS01\Departments\Finance`, status **`OK`**.
- `Test-Path T:\` → `False`; `Get-ChildItem T:\` → *Cannot find path 'T:\' because it does not exist.*
- Explorer shows `Finance (T:)` without a capacity bar ([screenshot](screenshots/INC004_wks-002_explorer_missing_t.png)).

## Investigation

1. `gpresult /r /scope user`: both user GPOs applied at 11:24:27. Policy works, which separates this incident from INC003 and INC006.
2. The `T:` item in `Drives.xml` points to `\\FS01\Departments\Finance`; `Test-Path` of that path from WKS-001 → `False`.
3. The user's view of `\\FS01\Departments` shows only `Finance-2026`: access-based enumeration still shows the folder, because its ACL did not change. This was the key clue.
4. FS01: `Finance-2026` instead of `Finance`. Its `LastWriteTime` (2026-12-07 09:40:03) did not change with the rename, so it does not tell when the rename happened.
5. Who renamed it: **not determinable**. `auditpol /get /subcategory:"File System"` on FS01 → *No Auditing*; File Share auditing (D-087) records changes to shares, not to folders. The same limitation as INC005 before D-087.
6. No Group Policy events in the System log and no `Group Policy*` events in the Application log at the 11:24 sign-in, although both logs were readable as the user. Not explained.

## OSI layer

Layer 7 — the drive mapping points to a path that no longer exists. Name resolution, SMB and the share were working.

## Root cause

The target folder of the drive-mapping preference item was renamed on the file server (simulated). The mapping still connects to the share path and reports `OK`, but the folder behind it is gone.

## Resolution

```text
PS> Invoke-Command FS01 { Rename-Item "$root\Finance-2026" -NewName 'Finance'; … }
  dir Finance
  …
Finance items: 1
SDDL same as before: True
PS> Test-Path '\\FS01\Departments\Finance'
True
```

## Validation

| Check | Command / source | Expected | Result |
|---|---|---|---|
| Drive without signing out | `Test-Path T:\` on WKS-002 | `True` | PASS — straight after the rename back |
| After signing in again (11:34) | `net use`; `Get-ChildItem T:\` | `OK`; the user's file | PASS — `P:` and `T:` `OK`; `fiona_test.txt` |
| Write, read, delete | `Set-Content`, `Get-Content`, `Remove-Item` on `T:\` | Works | PASS — test file written, read back and removed |
| User's view of the share | `Get-ChildItem \\FS01\Departments -Directory` | `Finance` only | PASS |
| Explorer | [screenshot](screenshots/INC004_wks-002_explorer_t_restored.png) | Capacity bar | PASS — `Finance (T:)` with capacity bar |

## Follow-up

- **`net use` reported `OK`** for a mapping whose folder did not exist: the status describes the connection to the share, not the path behind it.
- **Help desk check order** for "drive shown but does not open": `gpresult` (policy applied?) → the path in the drive mapping → `Test-Path` on the UNC path → what the user sees in the share (with ABE, a renamed folder still appears under its new name).
- **No audit trail for the rename.** Recommendation for production, not a lab decision: File System auditing with a SACL on the share root, so that renames and deletions can be attributed.
