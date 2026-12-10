# INC011 — Workstation clock 30 minutes ahead of the domain

| | |
|---|---|
| **Date** | 2026-12-10 (Phase 17) |
| **Type** | Simulated: the clock of WKS-002 was moved forward on purpose by a local administrator |
| **Affected** | WKS-002 and its user `fiona.grant` |
| **Impact** | None visible to the user: logon and the department drive worked. Every timestamp written on WKS-002 during the fault was 30 minutes ahead, so its logs did not line up with DC01. DC01 logged Kerberos failures for the workstation |
| **OSI layer** | Layer 7 — Kerberos and the Windows Time service; the network was working |
| **Related** | [Phase 17 validation](../evidence/phase-17-backup-recovery/validation.md) (checks 44–47), [D-014](../docs/decisions.md), LL-106 |

## Issue

A workstation's clock drifts far from the domain time. The textbook expectation, based on the five-minute Kerberos tolerance (`MaxClockSkew`), was that the user would fail to log on or to open the file share. The incident tests that expectation on WKS-002 with a 30-minute difference. **The fault was simulated.**

## Before

About 10:23 on 2026-12-10, `fiona.grant` signed in on WKS-002 ([screenshot](screenshots/INC011_before_time_ok.png)):

- `w32tm /stripchart` to DC01: −1.757 s, shortly after the workstation started. Not investigated further.
- Kerberos tickets cached, including `krbtgt/AD.PAKNAOO.TEST` and `cifs/FS01`.
- `T:\` listed `fiona_test.txt`.
- `w32tm /query /source` as the user: *Access is denied* — checking the time source needs an administrator.

## The fault

As the local `wksadmin` on WKS-002 (password read from Windows LAPS in ADUC by the help desk account `adm-ewan.campbell`; never shown on a screenshot), in an elevated window ([screenshot](screenshots/INC011_fault_injected.png)):

```text
PS> Stop-Service w32time
PS> Set-Date (Get-Date).AddMinutes(15) | Out-Null
WKS-002 clock now: 11:00:53 | w32time: Stopped
PS> w32tm /query /source
The following error occurred: The service has not been started. (0x80070426)
PS> Stop-Service w32time
PS> Set-Date (Get-Date).AddMinutes(15) | Out-Null
WKS-002 clock now: 11:15:55 | w32time: Stopped
PS> w32tm /stripchart /computer:10.20.20.10 /samples:2 /dataonly
11:15:58, -1799.9708691s
11:16:00, -1799.9707563s
```

The Time service was stopped first, so it could not correct the clock: WKS-002 was 30 minutes ahead of DC01.

## Symptoms

- **The user was not affected.** `fiona.grant` signed in, tickets were issued and `T:\` worked ([screenshot](screenshots/INC011_symptom_logon.png): taskbar clock 11:22 while the real time was about 10:52, as reported).
- **DC01 logged the skew:** event 4769 with status `0x25` (*clock skew too great*) from 10.20.10.101 at 10:49:29 and 10:51:19. The TGT request of `fiona.grant` at 10:51:17 (4768) has status `0x0`.
- **On WKS-002:** `klist tgt` showed `TimeSkew -29:59 minute(s)` (as reported).
- **Logs out of order:** Time-Service events 37 on WKS-002 stamped 11:31:55–11:31:56 appear later than the correction at 11:01:56, although they happened before it (as reported).

## Investigation

- **Tolerance not changed:** `MaxClockSkew = 5` on DC01 (`secedit` export), the default.
- **Audit in place:** `Kerberos Authentication Service` is audited for Success and Failure on DC01, which is why the `0x25` events exist.
- **Failures in the DC01 log** for 10.20.10.101 in the fault window: two 4769 `0x25`; no failed 4768 or 4771 for `fiona.grant`.
- **Who changed the time:** the System log on WKS-002, Kernel-General event ID 1, records the process and the change (as reported).

## OSI layer

Layer 7 — Kerberos and the Windows Time service. Name resolution, routing and SMB were working.

## Root cause

System log on WKS-002, Kernel-General ID 1: `powershell.exe` moved the clock forward by 900 s twice, at 11:00:52 and 11:15:55 in the skewed clock (as reported). With the Time service stopped, nothing corrected it. In the lab this was simulated.

## Resolution

As `wksadmin` ([screenshot](screenshots/INC011_after_time_fixed.png)):

```text
PS> Start-Service w32time
PS> w32tm /resync /force
Sending resync command to local computer
The computer did not resync because no time data was available.
WKS-002 clock now: 11:02:02 | w32time: Running
PS> w32tm /query /source
DC01.ad.paknaoo.test
PS> w32tm /stripchart /computer:10.20.20.10 /samples:3 /dataonly
11:02:02, +00.0000909s
11:02:04, -00.0000112s
11:02:06, +00.0000315s
PS> Reset-LapsPassword
LAPS reset requested at 11:02:10
```

Starting the service corrected the clock at once: Kernel-General ID 1 by `svchost.exe` with a change of −1,799,961 ms, and Time-Service ID 35, synchronising with `DC01.ad.paknaoo.test` (as reported). `w32tm /resync /force` itself returned *no time data was available*, as for BK01 in Phase 16.

## Validation

| Check | Command / source | Expected | Result |
|---|---|---|---|
| Offset | `w32tm /stripchart` to DC01 | Near 0 | PASS — +0.00009 s |
| Time source | `w32tm /query /source` | DC01 | PASS — `DC01.ad.paknaoo.test` |
| User's ticket | `klist tgt` as `fiona.grant` — [screenshot](screenshots/INC011_after_user_ok.png) | `TimeSkew` 0 | PASS — `+ 0:00 minute(s)` |
| Department drive | `Get-ChildItem T:\` | Lists the user's file | PASS — `fiona_test.txt` |
| DC01 after the fix | 4768, 4769, 4771 from 10.20.10.101 after 11:02 | Status `0x0` only | PASS — 4768 at 11:05:07; 4769 for `WKS-002$`, `FS01$`, `DC01$` and `krbtgt` between 11:05:07 and 11:07:51, all `0x0` |
| LAPS after use | `msLAPS-PasswordExpirationTime` of WKS-002 | Rotated | PASS — 2027-01-03 09:40 (as reported) → 2027-01-09 11:02 |

**Side finding:** two 4771 events with status `0x18` (bad password) for `Administrator` from WKS-001, at 10:27:01 and 10:37:53, were typing mistakes during the session (as reported), below the lockout threshold.

## Follow-up

- **Lesson (LL-106):** with a 30-minute skew the user saw nothing. The skew showed on DC01 (4769 with `0x25`) and in `klist tgt` on the workstation (`TimeSkew`), and in timestamps that no longer line up between machines.
- **Not explained:** exactly when the Kerberos client starts compensating (no `0x25` at the TGT request at 10:51:17); the −1.76 s offset shortly after start-up.
- **Audit verification (Phase 18):** the 4768, 4769 and 4771 events from this incident are evidence for the audit review; the `0x18` pattern is also input for password-spraying detection in repository 3.
