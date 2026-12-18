# INC010 — WinRM access denied for a systems administrator

| | |
|---|---|
| **Dates** | 2026-12-15 (found), 2026-12-18 (fixed and validated), Phase 19 |
| **Type** | Real finding during the build, not a simulation |
| **Affected** | Members of `GG_IT_SYSADMINS` (tested with `adm-sophie.clarke`) managing FS01 |
| **Impact** | No remote management of FS01 with a named systems administration account; the only working route for the role was the shared local Administrator through its LAPS password |
| **OSI layer** | Layer 7 — authorisation at the WinRM endpoint |
| **Related** | [D-093](../docs/decisions.md), [Phase 19 validation](../evidence/phase-19-incidents/validation.md), [`scripts/19-Set-ServerAdminsGpo.ps1`](../scripts/19-Set-ServerAdminsGpo.ps1), D-059, D-063 |

## Issue

A systems administrator cannot manage FS01 remotely, although the role holds FS01's LAPS password (GPO-SRV-LAPS, decryptor `GG_IT_SYSADMINS`). **Not simulated:** found while recording the baseline for the other Phase 19 incidents.

## Before

FS01 on 2026-12-15:

```text
Endpoint: NT AUTHORITY\INTERACTIVE AccessAllowed, BUILTIN\Administrators AccessAllowed, BUILTIN\Remote Management Users AccessAllowed
Administrators: FS01\Administrator, PAKNAOO\Domain Admins
Remote Management Users:
```

`GG_IT_SYSADMINS` was in neither of the two local groups that the endpoint allows.

## Symptoms

2026-12-15, 11:50, from WKS-001 as `adm-sophie.clarke` (enabled, not locked, member of `GG_IT_SYSADMINS` only; credential entered with `Read-Host -AsSecureString`):

```text
ERROR: Connecting to remote server FS01 failed with the following error message : Access is denied. For more information,
see the about_Remote_Troubleshooting Help topic.
```

## Investigation

- **Authentication succeeded:** FS01's Security log has two 4624 events, logon type 3, for `adm-sophie.clarke` at 11:50:18. The denial is authorisation at the WinRM endpoint.
- **No trace in WinRM's own log:** `Microsoft-Windows-WinRM/Operational` had no error or warning entries for the attempt.
- **Not the network:** WinRM from WKS-001 to FS01 is allowed by OPNsense and the host firewall (D-035, D-051), and works for Domain Admins.
- **Effect in practice:** the role would be pushed to the shared `FS01\Administrator` account through LAPS instead of its named accounts, with no per-person audit trail.

## OSI layer

Layer 7 — authorisation. The connection and the Kerberos authentication worked.

## Root cause

`GG_IT_SYSADMINS` had no authorisation path to WinRM on member servers: it was neither in the local Administrators group nor in Remote Management Users. The delegation of Phase 14 covered AD objects and LAPS, not local rights on the servers.

## Resolution

D-093: a new GPO, `GPO-SRV-Sysadmins-LocalAdmin`, linked to `OU=Servers` only, adds `GG_IT_SYSADMINS` to `BUILTIN\Administrators` through Restricted Groups (*Member of*), applied on 2026-12-18 with [`scripts/19-Set-ServerAdminsGpo.ps1`](../scripts/19-Set-ServerAdminsGpo.ps1):

```text
19-Set-ServerAdminsGpo.ps1 version 2026-12-18.1 on WKS-001 as paknaoo\administrator
[+] GPO created: GPO-SRV-Sysadmins-LocalAdmin
[=] Description
[+] GpoStatus set to UserSettingsDisabled
[+] GptTmpl.inf written: GG_IT_SYSADMINS __Memberof BUILTIN\Administrators
[+] gPCMachineExtensionNames set: Security CSE
[+] Version 0 -> 1 (AD and GPT.INI)
[+] Link created: OU=Servers,OU=Computers,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test
[=] Not in effect on OU=Domain Controllers,DC=ad,DC=paknaoo,DC=test
[=] Not in effect on OU=Tier0Servers,OU=Computers,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test
Done. Changes: 6
```

## Validation

| Check | Command / source | Expected | Result |
|---|---|---|---|
| Local Administrators on FS01 | `gpupdate`; `Get-LocalGroupMember Administrators` | `GG_IT_SYSADMINS` added, nothing removed | PASS — `FS01\Administrator, PAKNAOO\Domain Admins, PAKNAOO\GG_IT_SYSADMINS` |
| Change recorded | 4732 on FS01 | Member added | PASS — 08:24:48, group Administrators, by `FS01$` |
| Remote management of FS01 | `Invoke-Command FS01 -Credential` as `adm-sophie.clarke` | Connected, administrator | PASS — `connected as paknaoo\adm-sophie.clarke \| admin True` |
| Tier 0 out of scope | The same to BK01 and DC01 | Denied | PASS — both *Access is denied* |

## Follow-up

- **Rollback:** remove the link, then `Remove-LocalGroupMember` on each server: membership added by Restricted Groups stays on the server after the GPO stops applying.
- **Lesson:** delegation in AD (D-061, D-063) and local rights on the servers are two separate things; a role that can read a server's LAPS password but cannot log on with its own account will end up using the shared one.
