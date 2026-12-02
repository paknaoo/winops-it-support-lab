# INC001 — Locked administrative account

| | |
|---|---|
| **Date** | 2026-12-01 (Phase 14) |
| **Type** | Real fault during the build, not a simulation |
| **Affected** | `adm-sophie.clarke` (systems administration role) |
| **Impact** | The account could not log on until unlocked; the LAPS role tests waited a few minutes |
| **OSI layer** | Layer 7 — authentication (Kerberos pre-authentication) |
| **Related** | [D-032](../docs/decisions.md) (lockout policy), [D-060](../docs/decisions.md) (help desk scope), [Phase 14 validation](../evidence/phase-14-delegation-laps/validation.md), LL-073 |

## Issue

Starting a PowerShell session as `adm-sophie.clarke` with `runas` on WKS-001 failed repeatedly, and then the account was locked.

## Symptoms

```text
PS> runas /user:PAKNAOO\adm-sophie.clarke powershell.exe
RUNAS ERROR: Unable to run - powershell.exe
1326: The user name or password is incorrect.
…  (five attempts in total)
PS> runas /user:PAKNAOO\adm-sophie.clarke powershell.exe
RUNAS ERROR: Unable to run - powershell.exe
1909: The referenced account is currently locked out and may not be logged on to.

PS> Get-ADUser adm-sophie.clarke -Properties LockedOut, badPwdCount, lockoutTime, LastBadPasswordAttempt | …
SamAccountName         : adm-sophie.clarke
LockedOut              : True
badPwdCount            : 5
LastBadPasswordAttempt : 01/12/2026 11:40:48
LockoutTime            : 01/12/2026 11:40:48
```

## Investigation

1. **Where did the bad attempts come from?** A lockout can be caused by a user, a stale credential on another machine, or an attack. The DC01 Security log answers which:

   ```text
   PS> Invoke-Command -ComputerName DC01 { Get-WinEvent -FilterHashtable @{LogName='Security'; Id=4740,4771,4625; …} | … }
   01/12/2026 11:39:05 4771 Client Address: ::ffff:10.20.10.100 ; Failure Code: 0x18
   01/12/2026 11:39:32 4771 Client Address: ::ffff:10.20.10.100 ; Failure Code: 0x18
   01/12/2026 11:39:51 4771 Client Address: ::ffff:10.20.10.100 ; Failure Code: 0x18
   01/12/2026 11:40:13 4771 Client Address: ::ffff:10.20.10.100 ; Failure Code: 0x18
   01/12/2026 11:40:48 4771 Client Address: ::ffff:10.20.10.100 ; Failure Code: 0x18
   01/12/2026 11:40:48 4740 Caller Computer Name: WKS-001
   01/12/2026 11:41:04 4771 Client Address: ::ffff:10.20.10.100 ; Failure Code: 0x12
   01/12/2026 11:41:18 4771 Client Address: ::ffff:10.20.10.100 ; Failure Code: 0x12
   ```

2. **Reading the events.** Event 4771 is a failed Kerberos pre-authentication. Failure code `0x18` means a wrong password; the fifth one reached the threshold of D-032 (five attempts), and 4740 recorded the lockout with WKS-001 as the caller. The two later 4771 events with `0x12` (*client's credentials have been revoked*) are the attempts made while the account was locked.
3. **Is this an attack?** Every failure came from 10.20.10.100 — WKS-001, where the `runas` attempts were being typed — in the same two minutes. No other source appears. This is a mistyped or wrongly set password, not password guessing.
4. **Which password was wrong?** The password had been reset an hour earlier, at 10:41, by the administrator with a single `Read-Host -AsSecureString` and no confirmation. Whether the typo was made then or at the `runas` prompt cannot be determined from the evidence.

## Root cause

A wrong password entered five times in a row, which is the lockout threshold. The exact point of the mistake — at the reset or at logon — could not be established, because the reset did not ask for the password twice.

## Resolution

The account belongs to the systems administration role, which the help desk cannot manage by design: the help desk's unlock right applies only to `OU=Users`, and the test earlier the same day showed `Unlock-ADAccount adm-sophie.clarke` refused for `adm-ewan.campbell` (D-060). The call was escalated to the break-glass account, which reset the password with a confirmed entry and unlocked the account:

```text
PS> $p1 = Read-Host -AsSecureString 'New password'
PS> $p2 = Read-Host -AsSecureString 'Confirm new password'
PS> if ([Net.NetworkCredential]::new('', $p1).Password -ceq [Net.NetworkCredential]::new('', $p2).Password) {
      Set-ADAccountPassword adm-sophie.clarke -Reset -NewPassword $p1
      Unlock-ADAccount adm-sophie.clarke
      'Password set and account unlocked'
    } else { 'Mismatch - nothing changed' }
Password set and account unlocked
PS> Remove-Variable p1, p2
```

## Validation

| Check | Command / source | Expected | Result |
|---|---|---|---|
| Account state | `Get-ADUser adm-sophie.clarke -Properties LockedOut, badPwdCount` | `False`, 0 | PASS |
| Logon | `runas /user:PAKNAOO\adm-sophie.clarke powershell.exe` | Session starts | PASS |
| Role works | `whoami /groups`, `Get-LapsADPassword` in that session | Both role groups; LAPS metadata decrypts | PASS — see [Phase 14 validation](../evidence/phase-14-delegation-laps/validation.md), check 22 |

```text
SamAccountName    LockedOut badPwdCount
adm-sophie.clarke     False           0
```

## Follow-up

- **Lesson:** an administrator setting a password for someone else enters it twice and compares the two before applying it (LL-073). The confirmed reset above is the pattern.
- **Escalation path:** the help desk cannot unlock or reset `adm-` accounts. In this lab only the break-glass account can; a production design would give that to a separate, small tier-0 group.
- **Planned scenario:** INC001 in the original incident list was a locked user account for Phase 19. This real case covers the investigation of an administrative account; the Phase 19 scenario can use a standard user unlocked by the help desk, which is the path most calls take.
