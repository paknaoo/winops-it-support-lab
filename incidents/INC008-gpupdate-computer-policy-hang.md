# INC008 — gpupdate hangs on computer policy after a firewall change

| | |
|---|---|
| **Date** | 2026-10-31 (Phase 13) |
| **Type** | Real fault during the build, not a simulation |
| **Affected** | WKS-001, the administration workstation |
| **Impact** | Computer policy could not be refreshed on demand; user policy and all network services kept working |
| **OSI layer** | Layer 7 — the Group Policy Client service on the workstation; the network was ruled out |
| **Related** | [Phase 13 validation](../evidence/phase-13-firewall-policy/validation.md), [D-056](../docs/decisions.md), [LL-063](../docs/lessons-learned.md) |

## Issue

Shortly after the TEMP-BUILD rules were deleted from FW01, `gpupdate /force` on WKS-001 did not complete computer policy.

## Symptoms

- `gpupdate /force`, started at 10:34:51, stayed on *Updating policy...* for ten minutes, then reported:

```text
Computer Policy update has not completed in the expected time. Exiting...
User Policy update has completed successfully.
```

- In the same window, straight afterwards, WinRM to DC01 and FS01 and HTTPS to the internet worked:

```text
PS> Invoke-Command -ComputerName dc01, fs01 -ScriptBlock { hostname }
DC01
FS01
PS> (Invoke-WebRequest https://www.microsoft.com -UseBasicParsing).StatusCode
200
```

- The same command had completed normally at 10:00, around the cutover and before the clean-up.

## Investigation

1. **Suspect the most recent change.** The rules had just been changed, so the first question was whether the firewall now blocked something Group Policy needs (LDAP, Kerberos, SMB to SYSVOL, RPC).
2. **Did the network path work?** The user part of the same `gpupdate` run went through exactly that path — DC discovery, LDAP bind, download of the GPOs from SYSVOL — and finished in under a second (events 4005 → 8005 at 10:44:52). The FW01 Live View, filtered on `10.20.20`, showed no blocked packets from USERS to DC01 or FS01. The path to the domain controller was working.
3. **What did the Group Policy log say?** `Microsoft-Windows-GroupPolicy/Operational` on WKS-001:

```text
10:00:39  4004  Starting manual processing of policy for computer PAKNAOO\WKS-001$.
10:00:40  8004  Completed manual processing of policy for computer PAKNAOO\WKS-001$ in 0 seconds.
10:15:41  4115  Group Policy Service started.
10:15:41  5321  A previous instance of the Group Policy Client Service was detected.
10:30:06  4115  Group Policy Service started.
10:30:06  5321  A previous instance of the Group Policy Client Service was detected.
10:34:51  5321  GP Refresh Attribution: Target=Machine … GPUpdatePID=11052 Account="PAKNAOO\Administrator"
10:35:32  5321  GP Refresh Attribution: Target=User … ParentProcess="svchost.exe [Schedule]" Account="NT AUTHORITY\NETWORK SERVICE"
10:44:52  5321  GP Refresh Attribution: Target=User … GPUpdatePID=11052 Account="PAKNAOO\Administrator"
10:44:52  4005  Starting manual processing of policy for user PAKNAOO\Administrator.
10:44:52  5326  Group Policy successfully discovered the Domain Controller in 32 milliseconds.
10:44:52  8005  Completed manual processing of policy for user PAKNAOO\Administrator in 0 seconds.
```

   - The request for computer policy at 10:34:51 was received (5321, `Target=Machine`), but **no 4004 followed**: computer policy processing never started. It did not fail on the network; it never began.
   - Exactly ten minutes later the same `gpupdate` process (PID 11052) gave up on the computer part and asked for user policy, which ran at once.
   - At 10:15:41 and 10:30:06 the log shows the service's start-up sequence (4115) and a previous instance being detected (5321), with no boot policy processing (no 4000). The workstation had not been restarted.
4. **Did the service crash?** The System log from 10:10 to 10:50 had no service failures (7031, 7034), no unexpected shutdown (6008) and no start or stop of the event log (6005, 6006): nothing explains the service start-up entries.

## Root cause

**Not determined.** The evidence places the fault in the Group Policy Client service on WKS-001: a request for computer policy was accepted but never processed, after two unexplained service start-up sequences. The firewall is ruled out by the working user policy in the same run and by the empty block log. Why the service got into this state was not proven, and no cause is claimed here.

The timing next to the firewall clean-up is a coincidence as far as the evidence shows.

## Resolution

WKS-001 was restarted. After the restart:

```text
10:54:00  4000  Starting computer boot policy processing for PAKNAOO\WKS-001$.
10:54:04  8000  Completed computer boot policy processing for PAKNAOO\WKS-001$ in 3 seconds.
10:57:36  4004  Starting manual processing of policy for computer PAKNAOO\WKS-001$.
10:57:37  8004  Completed manual processing of policy for computer PAKNAOO\WKS-001$ in 0 seconds.
10:57:37  4005  Starting manual processing of policy for user PAKNAOO\Administrator.
10:57:37  8005  Completed manual processing of policy for user PAKNAOO\Administrator in 0 seconds.
```

## Validation

| Check | Command / source | Expected | Result |
|---|---|---|---|
| Computer and user policy | `gpupdate /force` | Both complete | PASS |
| Processing events | Group Policy Operational log | 4000 → 8000, 4004 → 8004, 4005 → 8005 | PASS |
| No firewall blocks during the refresh | FW01 Live View after the restart | No blocks to 10.20.20.x; only UDP 443 (QUIC) | PASS — [screenshot](../evidence/phase-13-firewall-policy/screenshots/phase13_livelog_quic_udp443.png) |

## Follow-up

- **Lesson:** read the Group Policy Operational log before changing the firewall (LL-063). The log separated "never started" from "failed on the network" in one query.
- **If it happens again:** before restarting, collect `Get-Service gpsvc`, the Group Policy Operational log and `gpresult /h`, so that the service state is recorded while it is still broken. That is what would turn this record into a root cause.
- **Evidence not captured:** the Live View screenshot filtered on `10.20.20` during the fault is recorded in the build notes but was not provided.
