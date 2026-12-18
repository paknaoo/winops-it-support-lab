# INC006 — User GPO not applying after it was scoped to a group

| | |
|---|---|
| **Date** | 2026-12-15 (Phase 19) |
| **Type** | Simulated: the security filtering of `GPO-USR-Screen-Lock` narrowed to `GG_FINANCE` |
| **Affected** | Every user under `OU=Users`, including the Finance group the change was meant for (tested with `fiona.grant` on WKS-002) |
| **Impact** | The screen-saver lock policy stopped applying; every tool reported success |
| **OSI layer** | Layer 7 — GPO permissions |
| **Related** | [Phase 19 validation](../evidence/phase-19-incidents/validation.md), [D-037](../docs/decisions.md), LL-116 |

## Issue

The screen-saver lock policy stops applying, even for the group it was meant for. **The fault was simulated.**

## Before

- `GPO-USR-Screen-Lock`: linked to `PAKNAOO/Users`; user version 5 in AD and SYSVOL; five settings — screen saver enabled, specific screen saver, password protection, changing it prevented, timeout.
- Permissions, five entries: Authenticated Users `GpoApply`; Domain Admins, Enterprise Admins and SYSTEM `GpoEditDeleteModifySecurity`; Enterprise Domain Controllers `GpoRead`.
- WKS-002, `HKCU\Software\Policies\Microsoft\Windows\Control Panel\Desktop`: `ScreenSaveActive = 1`, `ScreenSaverIsSecure = 1`, `ScreenSaveTimeOut = 600`, `SCRNSAVE.EXE = scrnsave.scr`.

## The fault

An administrator "scoped" the GPO to Finance: `GG_FINANCE` given `GpoApply`, then Authenticated Users removed.

```text
PS> Set-GPPermission -Guid $gs.Id -TargetName 'GG_FINANCE' -TargetType Group -PermissionLevel GpoApply | Out-Null
PS> Set-GPPermission -Guid $gs.Id -TargetName 'Authenticated Users' -TargetType Group -PermissionLevel None -Replace | Out-Null
Group Policy requires each computer account to have permission to read GPO data from a domain controller in order for
User Group Policy settings to be successfully applied. Removing the Authenticated Users group may prevent processing of
User Group Policies. For more information, please see https://support.microsoft.com/kb/3163622
Do you want to continue ?
Y
WARNING: Group Policy requires each computer account to have permission to read GPO data … Please add the Domain
Computers or the Authenticated Users security group with at least read-only permissions. …
  perm GG_FINANCE | GpoApply | Denied False
  perm Domain Admins | GpoEditDeleteModifySecurity | Denied False
  perm Enterprise Admins | GpoEditDeleteModifySecurity | Denied False
  perm ENTERPRISE DOMAIN CONTROLLERS | GpoRead | Denied False
  perm SYSTEM | GpoEditDeleteModifySecurity | Denied False
User DS 5 | User SYSVOL 5
```

The prompt was confirmed on purpose, as part of the simulation. The version did not change: permission changes do not raise the GPO version.

## Symptoms

As `fiona.grant` on WKS-002 at 11:40:

- `gpupdate /target:user /force`: *User Policy update has completed successfully.*
- System log: 1503 at 11:40:15, *processed successfully*.
- `gpresult /r /scope user`: `GPO-USR-Screen-Lock` among the filtered-out GPOs with **`Not Applied (Unknown Reason)`**, although `fiona.grant` is a member of `GG_FINANCE`.
- The policy registry key was removed: `Key exists: False`.

Every tool reports success, and `gpresult` gives *Unknown Reason*, not *access denied* (LL-116).

## Investigation

The GPO permissions give Apply to the user group but no read access to computer accounts. Hypothesis: since MS16-072 the client reads user GPOs in the computer's security context, and WKS-002 is not a member of `GG_FINANCE`.

**Cause test:** `Domain Computers` given `GpoRead` only, with the scope kept on `GG_FINANCE`. After `gpupdate` the GPO applied again and all four registry values came back. The user-group filter itself works; the computer needs read access.

```text
  perm GG_FINANCE | GpoApply | Denied False
  perm Domain Computers | GpoRead | Denied False
  …
>         GPO-USR-Screen-Lock
>         GPO-USR-Drive-Mappings
ScreenSaveActive = 1
ScreenSaverIsSecure = 1
ScreenSaveTimeOut = 600
SCRNSAVE.EXE = scrnsave.scr
```

## OSI layer

Layer 7 — the permissions of the GPO object. Name resolution and the connection to DC01 worked; the other user GPO applied.

## Root cause

The user GPO's security filtering was narrowed to a user group by removing Authenticated Users, which also removed read access for computer accounts (MS16-072; simulated).

## Resolution

Permissions restored to the exact baseline — five entries, Authenticated Users `GpoApply`, no `GG_FINANCE`, no Domain Computers — because the lab design applies the screen lock to all users under `OU=Users` (D-037):

```text
  perm Authenticated Users | GpoApply | Denied False
  perm Domain Admins | GpoEditDeleteModifySecurity | Denied False
  perm Enterprise Admins | GpoEditDeleteModifySecurity | Denied False
  perm ENTERPRISE DOMAIN CONTROLLERS | GpoRead | Denied False
  perm SYSTEM | GpoEditDeleteModifySecurity | Denied False
```

## Validation

| Check | Command / source | Expected | Result |
|---|---|---|---|
| Permissions | `Get-GPPermission -All` | Baseline | PASS — the five baseline entries |
| Policy applied | `gpupdate /target:user /force`; `gpresult` | Both GPOs applied | PASS — GPO-USR-Screen-Lock and GPO-USR-Drive-Mappings |
| Settings on the client | Registry key of the policy | Four values | PASS — the four baseline values |

## Follow-up

- **Scoping a user GPO to a group:** keep Authenticated Users or Domain Computers with Read, and give Apply to the user group.
- **Only `Set-GPPermission` warns,** at the moment of the change; afterwards `gpupdate`, the System log and `gpresult` all point away from the cause (LL-116).
