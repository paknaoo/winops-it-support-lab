# Phase 10 — Group Policy: validation

**Dates:** 2026-10-27 (preparation, password policy, audit, workstation baseline and firewall, screen lock) and 2026-10-28 (WinRM restriction, final checks) · **Run from:** WKS-001, with DC01 managed over WinRM

The final configuration of all seven GPOs is in the [Group Policy report](reports/phase10_gpo_all.html), generated with `Get-GPOReport -All` on 2026-10-28.

## Checks

### Preparation

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | DHCP reservation for the admin workstation | `Get-DhcpServerv4Reservation -ComputerName dc01` — [screenshot](screenshots/phase10_dhcp_reservation_wks001.png) | 10.20.10.100 ↔ 00-50-56-3a-15-9c; WKS-001 keeps 10.20.10.100 after `ipconfig /renew` | PASS |
| 2 | ADMX Central Store in SYSVOL | `(Get-ChildItem $cs -Filter *.admx).Count` — [screenshot](screenshots/phase10_central_store_admx.png) | Templates in `\\ad.paknaoo.test\SYSVOL\…\PolicyDefinitions` | PASS — 224 `.admx` files and `en-US` |

### Default Domain Policy — passwords and lockout

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 3 | Password and lockout policy in the GPO | GPMC — [password](screenshots/phase10_ddp_password_policy.png), [lockout](screenshots/phase10_ddp_lockout_policy.png) | Length 14, complexity on, maximum age 0, minimum age 1 day, history 24; lockout 5 attempts, 15 min, reset after 15 min | PASS |
| 4 | Policy in effect for the domain | `Get-ADDefaultDomainPasswordPolicy` — [screenshot](screenshots/phase10_ddp_validation.png) | Same values as check 3 | PASS |

### GPO-Audit-Policy

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 5 | Advanced audit configured | GPMC — [screenshot](screenshots/phase10_gpo_audit_advanced.png); [report](reports/phase10_gpo_all.html) | Subcategories as in the [audit table](#audit-subcategories) | PASS |
| 6 | Effective audit policy on DC01 | `auditpol /get /category:*` (over WinRM) | Matches the GPO | PASS |
| 7 | Effective audit policy on WKS-001 | `auditpol /get` | Matches the GPO | PASS — after the missing *User Account Management* subcategory was added (LL-031) |
| 8 | Failed authentication is logged | DC01 Security log | Event 4771 after a deliberate wrong password | PASS |
| 9 | Account lifecycle is logged | DC01 Security log, test account `audit.test` | 4720 → 4728 → 4729 → 4726 | PASS |
| 10 | Process command lines are logged | WKS-001 Security log, event 4688 | `CommandLine` field populated | PASS |
| 11 | PowerShell Script Block Logging | WKS-001 `Microsoft-Windows-PowerShell/Operational`, event 4104 | Events from the current session | PASS — events at the second of `Get-Date` in a new session (LL-032) |
| 12 | Security log size | Policy registry value; Event Viewer — [screenshot](screenshots/phase10_eventlog_security_size_after.png); `Get-WinEvent -ListLog Security` on DC01 | 262144 KB (268435456 bytes) | PASS — WKS-001's log grew to 21.07 MB, beyond the old 20 MB limit; DC01 reports 268435456 bytes after a restart (LL-032) |

### GPO-WKS-Security-Baseline

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 13 | GPO applied to WKS-001 | `gpresult /r /scope computer` — [screenshot](screenshots/phase10_gpo_wks_baseline_gpresult.png) | GPO-WKS-Security-Baseline listed | PASS |
| 14 | Security options in the GPO | GPMC — [screenshot 1](screenshots/phase10_gpo_wks_baseline_secopts.png), [screenshot 2](screenshots/phase10_gpo_wks_baseline_secopts_2.png) | LAN Manager level, SMB signing, last signed-in hidden, secure desktop for UAC | PASS |
| 15 | All ten settings in effect | Registry, `Get-SmbClientConfiguration`, `Get-MpPreference` — [screenshot 1](screenshots/phase10_gpo_wks_baseline_gpresult.png), [screenshot 2](screenshots/phase10_gpo_wks_baseline_validation.png) | Values in the [baseline table](#workstation-baseline) | PASS — 10 of 10 |

### GPO-WKS-Firewall

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 16 | Firewall profiles from the GPO | GPMC — [screenshot](screenshots/phase10_gpo_wks_firewall_profiles.png); `Get-NetFirewallProfile -PolicyStore ActiveStore` | Domain, Private, Public: on, inbound Block, outbound Allow, log dropped packets, 16384 KB | PASS — after logging was added to the Private and Public profiles (LL-031) |
| 17 | Lab ICMP rule present | GPMC — [screenshot](screenshots/phase10_gpo_wks_firewall_icmp_rule.png); `Get-NetFirewallRule -PolicyStore ActiveStore` | `WKS-ICMP-Echo-In-Lab`, inbound, Allow, from 10.20.0.0/16 | PASS — see [open issue 2](#open-issues) |
| 18 | WKS-001 answers ping from the lab | DC01: `Test-Connection 10.20.10.100` | `StatusCode : 0` | PASS |
| 19 | Unsolicited inbound traffic dropped by the host firewall | DC01 → WKS-001 TCP 3389 and 9999; WFP audit event 5152 (enabled temporarily) — [screenshot](screenshots/phase10_wks_firewall_wfp_5152.png) | Connection fails and 5152 drop events from 10.20.20.10 | PASS — 5 drop events for port 9999 |
| 20 | Dropped packets written to `pfirewall.log` | `Get-ChildItem C:\Windows\System32\LogFiles\Firewall` — [screenshot](screenshots/phase10_wks_firewall_log_empty.png) | DROP entries | **OPEN** — header only; see [open issue 1](#open-issues) |

**Note on check 19:** a failed TCP test on its own does not prove that the firewall dropped the packet; a closed port also refuses the connection. The WFP 5152 events (*The Windows Filtering Platform has blocked a packet*) are the proof that the host firewall dropped it. The audit subcategory was enabled only for this test and disabled again.

### GPO-USR-Screen-Lock

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 21 | Policy applied to a standard user | `gpresult /r /user PAKNAOO\ewan.campbell /scope user` | GPO-USR-Screen-Lock applied | PASS |
| 22 | User cannot change the screen saver | Settings → Lock screen → Screen saver, as `ewan.campbell` — [screenshot](screenshots/phase10_usr_screenlock_ewan.png) | Access blocked by policy | PASS |

### GPO-SRV-WinRM-Restriction

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 23 | Before: WinRM on DC01 open to other sources | Host (10.20.40.1, temporary route): `Test-NetConnection 10.20.20.10 -Port 5985` | `TcpTestSucceeded : True` | PASS |
| 24 | Rule in the GPO | GPMC rule scope — [screenshot](screenshots/phase10_gpo_srv_winrm_rule_scope.png); report — [screenshot](screenshots/phase10_gpo_srv_winrm_report.png) | Block, TCP 5985 and 5986, remote `0.0.0.0-10.20.10.99, 10.20.10.101-255.255.255.255`, all profiles | PASS |
| 25 | Rule effective on DC01 | `Get-NetFirewallRule -PolicyStore ActiveStore` over WinRM | Enabled, Block, both address ranges | PASS |
| 26 | After: allowed source still works | WKS-001: `Invoke-Command -ComputerName dc01 { hostname }` | `DC01` | PASS |
| 27 | After: other sources blocked | Host: `Test-NetConnection 10.20.20.10 -Port 5985` — [screenshot](screenshots/phase10_host_winrm_after.png) | Ping succeeds, TCP fails | PASS — `PingSucceeded : True`, `TcpTestSucceeded : False` |

**Note on checks 23 and 27:** the host has no permanent route to the lab segments (D-001). A route to 10.20.20.0/24 via 10.20.40.254 was added to the active store only for this test and removed afterwards (D-038). An earlier attempt without the route left through the host's Wi-Fi adapter and failed for the wrong reason (LL-034).

### All GPOs

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 28 | GPOs applied per computer | `gpresult /r /scope computer` on WKS-001 and DC01 — [screenshot](screenshots/phase10_final_gpresult.png) | WKS-001: Security-Baseline, WKS-Firewall, Default Domain Policy, Audit-Policy. DC01: Default Domain Controllers Policy, SRV-WinRM-Restriction, Default Domain Policy, Audit-Policy | PASS |
| 29 | GPO inventory | `Get-GPO -All` — [screenshot](screenshots/phase10_gpo_list.png) | 7 GPOs, all `AllSettingsEnabled` | PASS |
| 30 | GPO backup | `Backup-GPO -All` | 7 backups | PASS — kept in `evidence-raw` only |

## Audit subcategories

| Category | Subcategory | Setting |
|---|---|---|
| Account Logon | Credential Validation, Kerberos Authentication Service, Kerberos Service Ticket Operations | Success, Failure |
| Account Management | Computer Account, Security Group, User Account Management | Success, Failure |
| Detailed Tracking | Process Creation | Success, Failure |
| DS Access | Directory Service Changes | Success, Failure |
| Logon/Logoff | Logon | Success, Failure |
| Logon/Logoff | Logoff; Special Logon | Success |
| Logon/Logoff | Account Lockout | Failure |
| Policy Change | Audit Policy Change, Authentication Policy Change | Success |
| System | Security State Change, Security System Extension, System Integrity | Success, Failure |

Also configured: *Force audit policy subcategory settings* (Enabled), *Include command line in process creation events*, *Turn on PowerShell Script Block Logging* (without invocation start/stop events) and a Security log of 262144 KB.

## Workstation baseline

| # | Setting | Effective value on WKS-001 |
|---|---|---|
| 1 | Turn off multicast name resolution (LLMNR) | `EnableMulticast = 0` |
| 2 | Configure NetBIOS settings: disable NetBIOS name resolution | `EnableNetbios = 0` |
| 3 | LAN Manager authentication level: NTLMv2 only, refuse LM and NTLM | `LmCompatibilityLevel = 5` |
| 4 | Microsoft network client: digitally sign communications (always) | `RequireSecuritySignature = True` |
| 5 | Interactive logon: don't display last signed-in | `DontDisplayLastUserName = 1` |
| 6 | UAC: switch to the secure desktop when prompting for elevation | `PromptOnSecureDesktop = 1` |
| 7 | Defender: real-time protection cannot be turned off; PUA detection | `DisableRealtimeMonitoring = False`, `PUAProtection = 1` (block) |
| 8 | Removable disks: deny write access | `Deny_Write = 1` |
| 9 | Turn off AutoPlay on all drives | `NoDriveTypeAutoRun = 255` |
| 10 | Windows Update: automatic download and scheduled install, active hours 08:00–23:00, deadlines quality 3 / feature 7 days, grace 2 days | `NoAutoUpdate = 0`, `AUOptions = 4`; other values in the [report](reports/phase10_gpo_all.html) |

## Open issues

**1. WKS-001 does not write dropped packets to `pfirewall.log` (check 20).**
The effective configuration is correct: `Get-NetFirewallProfile -PolicyStore ActiveStore` shows `LogBlocked : True` and 16384 KB, the active profile is `DomainAuthenticated`, and `NT SERVICE\mpssvc` has full control of the folder. The file still contains only its header, also after a restart and after the path was changed to `pfirewall-domain.log` (the new file was created with 0 bytes). `netsh advfirewall monitor show firewall` returns *An unrecoverable Windows Defender Firewall error (0x2)*. The blocking itself is proven by WFP 5152 events (check 19), so the control works and only its log is missing. The investigation was time-boxed (LL-035). The path in the GPO is back to the default `%systemroot%\system32\LogFiles\Firewall\pfirewall.log`.

*Lead for the next attempt:* the GPO configures firewall logging twice — in *Windows Firewall with Advanced Security* and in the legacy Administrative Templates (*Network → Network Connections → Windows Defender Firewall → Domain Profile: Allow logging*, *Protect all network connections*). An earlier version of the GPO had an empty log path in the legacy setting. Removing the legacy settings is the first thing to test. To be resumed with INC008 or on WKS-002 in Phase 15, which will show whether the problem is specific to WKS-001.

**2. The lab ICMP rule may require authentication (check 17).**
The GPO report lists `WKS-ICMP-Echo-In-Lab` with *Security: Require authentication*, which is how a rule set to *Allow the connection if it is secure* is reported; the WinRM block rule has no such line. No connection security (IPsec) rules exist, so a secure-only rule would not match plain ICMP, and the successful ping in check 18 may have been allowed by a local Windows rule instead (*Apply local firewall rules: Yes*). To be confirmed with `Get-NetFirewallRule -PolicyStore ActiveStore -DisplayName WKS-ICMP-Echo-In-Lab | Get-NetFirewallSecurityFilter` and, if needed, by changing the rule's action to *Allow the connection*.

## Output

Selected output from the WKS-001 transcripts (prompts shortened).

```text
PS> Get-DhcpServerv4Reservation -ComputerName dc01 -ScopeId 10.20.10.0 | Select-Object IPAddress, ClientId, Name, Description
IPAddress    ClientId          Name    Description
10.20.10.100 00-50-56-3a-15-9c WKS-001 Admin workstation - WinRM source for servers

PS> Get-ADDefaultDomainPasswordPolicy
ComplexityEnabled           : True
LockoutDuration             : 00:15:00
LockoutObservationWindow    : 00:15:00
LockoutThreshold            : 5
MaxPasswordAge              : 00:00:00
MinPasswordAge              : 1.00:00:00
MinPasswordLength           : 14
PasswordHistoryCount        : 24
ReversibleEncryptionEnabled : False
```

Audit events on DC01 after a wrong password and a test account's lifecycle:

```text
PS> Invoke-Command -ComputerName dc01 -ScriptBlock {
    Get-WinEvent -FilterHashtable @{LogName='Security'; Id=4720,4728,4729,4726,4771,4776,4625; StartTime=(Get-Date).AddMinutes(-10)} | ...
}
TimeCreated           Id Event
27/10/2026 11:16:25 4726 A user account was deleted.
27/10/2026 11:16:25 4729 A member was removed from a security-enabled global group.
27/10/2026 11:16:25 4728 A member was added to a security-enabled global group.
27/10/2026 11:16:25 4720 A user account was created.
27/10/2026 11:16:24 4771 Kerberos pre-authentication failed.

PS> Get-WinEvent -FilterHashtable @{LogName='Security'; Id=4688} -MaxEvents 5 | ... CommandLine
"C:\WINDOWS\system32\mmc.exe" "C:\Windows\System32\eventvwr.msc"
C:\Windows\System32\smartscreen.exe -Embedding
...

PS> Get-Date
27 October 2026 11:20:21
PS> Get-WinEvent -LogName 'Microsoft-Windows-PowerShell/Operational' -FilterXPath "*[System[EventID=4104]]" -MaxEvents 3 | Select-Object TimeCreated, Id
27/10/2026 11:20:21 4104
27/10/2026 11:20:21 4104
27/10/2026 11:20:21 4104
```

Workstation firewall:

```text
PS> Get-NetFirewallProfile -PolicyStore ActiveStore | Select-Object Name, LogBlocked, LogMaxSizeKilobytes
Name    LogBlocked LogMaxSizeKilobytes
Domain        True               16384
Private       True               16384
Public        True               16384

PS> Invoke-Command -ComputerName dc01 -ScriptBlock { Test-Connection 10.20.10.100 -Count 2 | Select-Object Address, StatusCode }
Address      : 10.20.10.100
StatusCode   : 0

PS> Get-WinEvent -FilterHashtable @{LogName='Security'; Id=5152} -MaxEvents 20 | ... | Where-Object Source -eq '10.20.20.10'
Time                Source      Dest         Port
27/10/2026 12:35:46 10.20.20.10 10.20.10.100 9999
27/10/2026 12:35:38 10.20.20.10 10.20.10.100 9999
27/10/2026 12:35:34 10.20.20.10 10.20.10.100 9999
27/10/2026 12:35:32 10.20.20.10 10.20.10.100 9999
27/10/2026 12:35:31 10.20.20.10 10.20.10.100 9999

PS> Get-Content C:\Windows\System32\LogFiles\Firewall\pfirewall.log
#Version: 1.5
#Software: Microsoft Windows Firewall
#Time Format: Local
#Fields: date time action protocol src-ip dst-ip src-port dst-port size tcpflags tcpsyn tcpack tcpwin icmptype icmpcode info path pid

PS> netsh advfirewall monitor show firewall
Global Settings:
An unrecoverable Windows Defender Firewall error (0x2) occurred.
```

WinRM restriction (host transcript first, then WKS-001):

```text
PS> Test-NetConnection 10.20.20.10 -Port 5985            # host, before
InterfaceAlias   : VMware Network Adapter VMnet15
SourceAddress    : 10.20.40.1
TcpTestSucceeded : True

PS> Invoke-Command -ComputerName dc01 -ScriptBlock { hostname }     # WKS-001, after
DC01

PS> Invoke-Command -ComputerName dc01 -ScriptBlock { Get-NetFirewallRule -PolicyStore ActiveStore -DisplayName 'SRV-WinRM-Block-Except-WKS001' | ... }
DisplayName   : SRV-WinRM-Block-Except-WKS001
Enabled       : True
Action        : Block
RemoteAddress : {0.0.0.0-10.20.10.99, 10.20.10.101-255.255.255.255}

PS> Test-NetConnection 10.20.20.10 -Port 5985            # host, after
InterfaceAlias         : VMware Network Adapter VMnet15
SourceAddress          : 10.20.40.1
PingSucceeded          : True
TcpTestSucceeded       : False
```
