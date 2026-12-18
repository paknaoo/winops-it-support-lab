# Phase 10 — Group Policy: validation

**Dates:** 2026-10-27 (preparation, password policy, audit, workstation baseline and firewall, screen lock), 2026-10-28 (WinRM restriction, final checks) and 2026-10-29 (firewall fixes after documentation review) · **Run from:** WKS-001, with DC01 managed over WinRM

The configuration of all seven GPOs on 2026-10-28 is in the [Group Policy report](reports/phase10_gpo_all.html), generated with `Get-GPOReport -All`. GPO-WKS-Firewall changed on 2026-10-29 (open issues 1 and 3); its section in that report shows the state before the fix. The final state is in the [GPO-WKS-Firewall report of 2026-10-29](reports/phase10fix_gpo_wks_firewall_final.html) and was read directly from the GPO store (open issue 3).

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
| 16 | Firewall profiles from the GPO | GPMC — [screenshot](screenshots/phase10_gpo_wks_firewall_profiles.png); `Get-NetFirewallProfile -PolicyStore ActiveStore` | Domain, Private, Public: on, inbound Block, outbound Allow, log dropped packets, 16384 KB | PASS — all three profiles defined in the GPO itself since 2026-10-29; before that the Domain profile's state and logging came from the legacy template ([open issues 1 and 3](#open-issues)) |
| 17 | Lab ICMP rule present and the only rule admitting ping | `Get-NetFirewallRule -PolicyStore ActiveStore` and `-PolicyStore "ad.paknaoo.test\GPO-WKS-Firewall"`, `Get-NetFirewallSecurityFilter` — [screenshot](screenshots/phase10fix_icmp_rule_verified.png) | `WKS-ICMP-Echo-In-Lab`, Allow, ICMPv4 type 8, from 10.20.0.0/16, no authentication required | PASS — verified 2026-10-29; [open issue 2](#open-issues) closed |
| 18 | WKS-001 answers ping from the lab | DC01: `Test-Connection 10.20.10.100` | `StatusCode : 0` | PASS |
| 19 | Unsolicited inbound traffic dropped by the host firewall | DC01 → WKS-001; WFP event 5152 — [screenshot](screenshots/phase10_wks_firewall_wfp_5152.png); `pfirewall.log` — [screenshot](screenshots/phase10fix_pfirewall_drop_listening_ports.png) | Drops recorded for traffic from 10.20.20.10 | PASS — 5 × 5152 for port 9999 (no listener); 5 × DROP in `pfirewall.log` for port 445 (listener, PID 4) on 2026-10-29 |
| 20 | Dropped packets written to `pfirewall.log` | `Get-Content …\pfirewall.log` — [before](screenshots/phase10_wks_firewall_log_empty.png), [after](screenshots/phase10fix_pfirewall_drop_listening_ports.png) | DROP entries | PASS — resolved 2026-10-29; see [open issue 1](#open-issues) |

**Note on check 19:** a failed TCP test on its own does not prove that the firewall dropped the packet; a closed port also refuses the connection. The proof is a record of the drop: WFP event 5152 (*The Windows Filtering Platform has blocked a packet*, audit enabled only for the test) for a port with no listener, and DROP lines in `pfirewall.log` for port 445, which has a listener. Drops to ports with no listener appear as 5152 events but not in `pfirewall.log` (LL-040).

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
| 27 | After: other sources blocked | Host: `Test-NetConnection 10.20.20.10 -Port 5985` — [screenshot](screenshots/phase10_host_winrm_after.png) | Ping succeeds, TCP fails | PASS — `PingSucceeded : True`, `TcpTestSucceeded : False`. Screenshot masked in Phase 20: host prompt shortened to `PS>`, repository path removed (LL-118) |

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

**1. WKS-001 did not write dropped packets to `pfirewall.log` (check 20) — RESOLVED 2026-10-29.**

*Symptom:* the file held only its header, although `Get-NetFirewallProfile -PolicyStore ActiveStore` showed `LogBlocked : True` and folder permissions were correct.

*Investigation, 2026-10-29:*

| Step | Result |
|---|---|
| Legacy Administrative Templates in GPO-WKS-Firewall (*Network Connections → Windows Defender Firewall*) — [Domain Profile](screenshots/phase10fix_legacy_fw_before.png), [Standard Profile](screenshots/phase10fix_legacy_fw_standard_before.png) | Domain Profile: *Protect all network connections* and *Allow logging* Enabled; Standard Profile: nothing configured |
| Domain profile in *Windows Firewall with Advanced Security* — [screenshot](screenshots/phase10fix_wfas_domain_logging_before.png) | Firewall state and logging *Not configured* |
| Legacy settings set to *Not configured*, restart — [screenshot](screenshots/phase10fix_logging_after_legacy_removal.png) | `…\WindowsFirewall\DomainProfile\Logging` key gone; Domain profile back to defaults (`LogBlocked : False`, 4096 KB) |
| Logging set in Advanced Security → Domain Profile (dropped packets, 16384 KB, default path), `gpupdate`, restart | Key present again; all three profiles `LogBlocked : True`, 16384 KB |
| DC01 → WKS-001 TCP 9999 (no listener) | Connection fails; no line in `pfirewall.log` |
| DC01 → WKS-001 TCP 445 (listener, PID 4) — [screenshot](screenshots/phase10fix_pfirewall_drop_listening_ports.png) | Connection fails; 5 DROP lines in `pfirewall.log` |

*Root cause — two contributing factors:*

- **Two configuration sources for one setting.** Domain-profile logging was defined only in the legacy template, not in Advanced Security. Both write to the same values under `HKLM\SOFTWARE\Policies\Microsoft\WindowsFirewall\DomainProfile`. On 2026-10-27 the legacy setting briefly had an empty log path. Removing the legacy setting deleted the whole key and silently returned the Domain profile to its defaults, which proves that Advanced Security had never defined it. DROP lines written at boot on 2026-10-29 (07:57:39) show that logging did work through the legacy setting once its path was set, so the problem was not a broken setting but a configuration nobody could reason about from one place (D-039).
- **The test could not produce the expected result.** All earlier tests targeted ports with no listener (3389, 9999). Those drops are recorded as WFP 5152 events but not in `pfirewall.log`. The most likely explanation, consistent with the results but not confirmed in documentation, is that packets to closed ports are dropped by the WFP port-scanning prevention (stealth) filter rather than by a firewall rule, and only rule-based drops are written to the file. A drop to port 445 was logged at once.

*Resolution:* legacy firewall templates removed from GPO-WKS-Firewall; logging configured only in Advanced Security; drop tests use a port with a listener.

**2. The lab ICMP rule might require authentication (check 17) — CLOSED 2026-10-29, hypothesis disproved.**

The GPO report lists `WKS-ICMP-Echo-In-Lab` with *Security: Require authentication*. Reading the rule directly — from the active store and from the GPO's own store, `ad.paknaoo.test\GPO-WKS-Firewall` — returns `Authentication : NotRequired`, `Encryption : NotRequired`, action Allow, ICMPv4 type 8. The only other enabled inbound ICMPv4 rule is the local *Core Networking — Destination Unreachable Fragmentation Needed* (type 3), which does not apply to echo requests. The successful ping in check 18 was therefore admitted by the GPO rule. The report line does not reflect the stored setting (LL-042). No configuration was changed.

**3. Domain profile firewall state no longer set by the GPO — RESOLVED 2026-10-29.**

Before 2026-10-29 the Domain profile's *Firewall state: On* came from the legacy *Protect all network connections* setting. The GPO report taken after the legacy settings were removed showed *Domain Profile Settings → Firewall state: Not Configured*. The firewall stayed on only because that is the Windows default, so the GPO no longer enforced it on the profile WKS-001 actually uses (`DomainAuthenticated`). Found while documenting issue 1 — a direct example of LL-039.

*Resolution:* the state was set in the GPO's own store with PowerShell, then read back from the GPO and from the active store after `gpupdate` ([screenshot](screenshots/phase10fix_domain_profile_state_on.png)). All three profiles are now defined in the GPO: enabled, inbound Block, outbound Allow, dropped-packet logging, 16384 KB. The final [GPO-WKS-Firewall report](reports/phase10fix_gpo_wks_firewall_final.html) (09:13) shows the same.

*Note on the final report:* it again lists *Allow logging* and *Protect all network connections* under the legacy Administrative Templates, although only `Set-NetFirewallProfile` and the Advanced Security logging dialog were used after the legacy settings were removed. This is the same shared storage seen from the other side: the values written through Advanced Security are the values the legacy templates display. It confirms LL-039 — the two are two views of one configuration, not two configurations — and means the report alone cannot show which tool set a value.

```text
PS> $gpo = Open-NetGPO -PolicyStore "ad.paknaoo.test\GPO-WKS-Firewall"
PS> Set-NetFirewallProfile -GPOSession $gpo -Name Domain -Enabled True
PS> Save-NetGPO -GPOSession $gpo

PS> Get-NetFirewallProfile -PolicyStore "ad.paknaoo.test\GPO-WKS-Firewall" |
    Select-Object Name, Enabled, DefaultInboundAction, DefaultOutboundAction, LogBlocked, LogMaxSizeKilobytes
Name                  : Domain
Enabled               : True
DefaultInboundAction  : Block
DefaultOutboundAction : Allow
LogBlocked            : True
LogMaxSizeKilobytes   : 16384
(Private and Public: identical values)

PS> gpupdate /force
PS> Get-NetFirewallProfile -PolicyStore ActiveStore | Select-Object Name, Enabled, DefaultInboundAction, LogBlocked, LogMaxSizeKilobytes
Domain   True Block True 16384
Private  True Block True 16384
Public   True Block True 16384
```

## Additional finding — local rules open TCP 135 and 7680 on workstations

Testing from DC01 after the fix ([screenshot](screenshots/phase10fix_pfirewall_drop_listening_ports.png)):

| Port | DC01 → WKS-001 | Allowed by | Source | Profile | Remote |
|---|---|---|---|---|---|
| 445 | Blocked | — | — | — | — |
| 135 | Open | Remote Assistance (DCOM-In) | Local | Domain | Any |
| 7680 | Open | Delivery Optimization (TCP-In), (UDP-In) | Local | Any | Any |

This is a direct consequence of *Apply local firewall rules: Yes* (D-036): built-in Windows rules admit traffic from any address regardless of the GPO. No change was made; the rules are to be disabled or restricted by GPO in Phase 13/14 (see D-036 update).

**Update (Phase 14, 2026-12-02):** `GPO-WKS-Firewall` now has inbound Block rules for TCP 135 and TCP/UDP 7680, and Delivery Optimization is limited to HTTP downloads, so 7680 no longer listens (D-067, [Phase 14 validation](../phase-14-delegation-laps/validation.md)). The end-to-end test from a second workstation is planned for Phase 15.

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

Firewall fix session, 2026-10-29 (WKS-001):

```text
PS> Get-NetFirewallRule -PolicyStore ActiveStore -DisplayName WKS-ICMP-Echo-In-Lab | Get-NetFirewallSecurityFilter | Select-Object Authentication, Encryption
Authentication  Encryption
   NotRequired NotRequired

PS> Get-NetFirewallRule -PolicyStore ActiveStore -Direction Inbound -Enabled True |
    Where-Object { ($_ | Get-NetFirewallPortFilter).Protocol -eq 'ICMPv4' } |
    Select-Object DisplayName, Action, PolicyStoreSourceType
DisplayName                                                                Action PolicyStoreSourceType
WKS-ICMP-Echo-In-Lab                                                        Allow           GroupPolicy
Core Networking - Destination Unreachable Fragmentation Needed (ICMPv4-In)  Allow                 Local

PS> Test-Path 'HKLM:\SOFTWARE\Policies\Microsoft\WindowsFirewall\DomainProfile\Logging'     # after legacy removal
False
PS> Get-NetFirewallProfile -PolicyStore ActiveStore -Name Domain | Select-Object Name, LogBlocked, LogFileName, LogMaxSizeKilobytes
Name   LogBlocked LogFileName                                           LogMaxSizeKilobytes
Domain      False %systemroot%\system32\LogFiles\Firewall\pfirewall.log                4096

PS> Get-NetFirewallProfile -PolicyStore ActiveStore | Select-Object Name, LogBlocked, LogMaxSizeKilobytes     # after logging set in Advanced Security
Name    LogBlocked LogMaxSizeKilobytes
Domain        True               16384
Private       True               16384
Public        True               16384

PS> Invoke-Command -ComputerName dc01 -ScriptBlock { 445, 135, 7680 | ForEach-Object { Test-NetConnection 10.20.10.100 -Port $_ -WarningAction SilentlyContinue | Select-Object RemotePort, TcpTestSucceeded } }
RemotePort 445   TcpTestSucceeded False
RemotePort 135   TcpTestSucceeded True
RemotePort 7680  TcpTestSucceeded True

PS> Get-Content C:\Windows\System32\LogFiles\Firewall\pfirewall.log -Tail 100 | Select-String '10.20.20.10'
2026-10-29 08:48:21 DROP TCP 10.20.20.10 10.20.10.100 49935 445 52 S 3003827375 0 65535 - - - RECEIVE 4
2026-10-29 08:48:22 DROP TCP 10.20.20.10 10.20.10.100 49935 445 52 S 3003827375 0 65535 - - - RECEIVE 4
2026-10-29 08:48:24 DROP TCP 10.20.20.10 10.20.10.100 49935 445 52 S 3003827375 0 65535 - - - RECEIVE 4
2026-10-29 08:48:28 DROP TCP 10.20.20.10 10.20.10.100 49935 445 52 S 3003827375 0 65535 - - - RECEIVE 4
2026-10-29 08:48:36 DROP TCP 10.20.20.10 10.20.10.100 49935 445 52 S 3003827375 0 65535 - - - RECEIVE 4
```
