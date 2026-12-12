# INC005 — Users can open but not save files on the department drive

| | |
|---|---|
| **Date** | 2026-12-04 (Phase 15) |
| **Type** | Simulated: an administrator error made on purpose, investigated with the lab's real tools |
| **Affected** | Every user of `\\FS01\Departments`; tested as `liam.murray` (Sales) on WKS-002 |
| **Impact** | Department files could be read but not saved |
| **OSI layer** | Layer 7 — SMB share authorisation |
| **Related** | [D-044](../docs/decisions.md), [Phase 15 validation](../evidence/phase-15-wks002/validation.md), LL-050, LL-089 |

## Issue

A Sales user reports that files on `T:` open, but saving fails.

## Before

Writing and reading on `T:` worked ([screenshot](screenshots/INC005_before_liam_write_ok.png)):

```text
PS> "INC005 before" | Out-File T:\INC005_before.txt
PS> Get-Content T:\INC005_before.txt
INC005 before
```

**The fault:** the share permission for `Authenticated Users` on `Departments` was changed from Change to Read.

## Symptoms

Reading still worked; writing was refused ([screenshot](screenshots/INC005_symptom_write_denied.png)):

```text
PS> Get-Content T:\INC005_before.txt
INC005 before
PS> "INC005 symptom" | Out-File T:\INC005_symptom.txt
Out-File : Access to the path 'T:\INC005_symptom.txt' is denied.
    + CategoryInfo          : OpenError: (:) [Out-File], UnauthorizedAccessException
```

## Investigation

1. **Is the user in the right groups?** Yes: `GG_SALES`, and through it `DL_FS_Sales_RW`.
2. **Do the NTFS permissions allow writing?** Yes: `DL_FS_Sales_RW` has Modify on the content of `D:\Shares\Departments\Sales` (D-045), unchanged.
3. **What do the share permissions allow?** `Get-SmbShareAccess -Name Departments` showed `Authenticated Users` with **Read**. Over the network, the effective access is the more restrictive of the share and NTFS permissions, so Read won (D-044).
4. **Who changed it?** This could not be found. The `File Share` audit subcategory is not enabled, so there was no event 5143 (*a network share object was modified*) in the FS01 Security log (LL-089).

## Root cause

The share permission on `Departments` was changed from Change to Read. In the lab this was done deliberately as an administrator error.

## Resolution

- `Authenticated Users` set back to Change on `Departments`, as D-044 defines.
- Liam's SMB session closed on FS01, because a change to a share's settings does not reach an open session (LL-050).

## Validation

| Check | Command / source | Expected | Result |
|---|---|---|---|
| Write and read on `T:` | `Out-File`, `Get-Content` as Liam — [screenshot](screenshots/INC005_after_write_ok.png) | Both succeed | PASS |
| Clean-up | `Remove-Item` of the test files; `dir T:\` | No test files | PASS |
| Share permissions | `Get-SmbShareAccess -Name Departments` | Administrators Full, Authenticated Users Change | PASS |

```text
PS> "INC005 after" | Out-File T:\INC005_after.txt
PS> Get-Content T:\INC005_after.txt
INC005 after
PS> Remove-Item T:\INC005_before.txt, T:\INC005_after.txt
PS> dir T:\
```

## Follow-up

- **Audit gap:** changes to share permissions leave no trace with the current audit policy, so the "who" of this incident is lost. Whether to enable `Audit File Share` (or `Detailed File Share`, which is far noisier) is decided in Phase 18. **Resolved in Phase 18 (2026-12-12):** `Audit File Share` on FS01 only (D-087); a test share change now records 5143 with the author and the old and new permissions.
- **Help desk check order:** for "can open but cannot save" on a share, check the share permissions as well as NTFS. With broad share permissions by design (D-044), a share that is not set to Change is itself the anomaly.
