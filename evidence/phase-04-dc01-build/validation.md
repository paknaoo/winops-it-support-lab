# Phase 04 — DC01 build (Server Core): validation

**Date:** 2026-10-15 · **Host:** DC01 — Windows Server 2025 Standard Evaluation, Server Core

## Checks

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | VM hardware | VM settings — [screenshot](screenshots/phase04_dc01_vm_hardware.png) | 2 GB RAM, 2 vCPU, NVMe disk, one NIC on `winops-servers`; no CD/DVD, sound, USB or printer | PASS |
| 2 | Base configuration in sconfig | sconfig main menu — [screenshot](screenshots/phase04_dc01_sconfig.png) | Computer name DC01, workgroup, remote management enabled, remote desktop disabled, updates download only | PASS |
| 3 | Host name | `hostname` | `DC01` | PASS |
| 4 | Static IP configuration | `Get-NetIPConfiguration` | 10.20.20.10, gateway 10.20.20.254, DNS 10.20.20.254 | PASS |
| 5 | Reach the SERVERS gateway | `Test-NetConnection 10.20.20.254` | `PingSucceeded : True` | PASS — closes Phase 03 D1 |
| 6 | Reach the internet through source NAT | `Test-NetConnection 1.1.1.1` | `PingSucceeded : True` | PASS — closes Phase 03 D2 |
| 7 | Resolve names through Unbound on FW01 | `Resolve-DnsName opnsense.org -Server 10.20.20.254` | A record returned | PASS — closes Phase 03 D3 |
| 8 | Full path: DNS, NAT and TCP | `Test-NetConnection opnsense.org -Port 443` | `TcpTestSucceeded : True` | PASS |
| 9 | Traffic matched and logged by the TEMP-BUILD rule | FW01 → Firewall → Log Files → Live View, filter 10.20.20.10 — [screenshot](screenshots/phase04_fw01_liveview_temp_build.png) | Pass entries from 10.20.20.10 labelled `TEMP-BUILD: SERVERS outbound during build` | PASS — closes Phase 03 D4 |
| 10 | No outstanding updates before promotion (D-010) | sconfig → 6 Install updates | No applicable updates | PASS — confirmed 2026-10-17, before promotion |
| 11 | Time zone | `Get-TimeZone` | `GMT Standard Time` | PASS — confirmed 2026-10-17 |

Checks 3–8 are shown in one console [screenshot](screenshots/phase04_dc01_validation.png).

**Note on checks 10 and 11:** confirmed at the start of the Phase 05 session, before any AD DS change. Recorded in the build notes; no screenshot was captured. Results: sconfig reported *No applicable updates*; `Get-TimeZone` returned `GMT Standard Time` — (UTC+00:00) Dublin, Edinburgh, Lisbon, London, `SupportsDaylightSavingTime : True`.

**Note on checks 10 and 11:** confirmed on DC01 at the start of Phase 05, before promotion. sconfig reported *No applicable updates*; `Get-TimeZone` returned `GMT Standard Time` — (UTC+00:00) Dublin, Edinburgh, Lisbon, London, `SupportsDaylightSavingTime : True`. The results were recorded during the build session; no screenshot was captured.

**Note on check 7:** the answer includes an AAAA record. This is DNS data returned by Unbound, not IPv6 connectivity; the lab remains IPv4-only (D-004).

## Firewall log (check 9)

All entries: interface SERVERS, direction in, action pass, label `TEMP-BUILD: SERVERS outbound during build`.

| Protocol | Destination | Corresponds to |
|---|---|---|
| ICMP | 10.20.20.254 | Check 5 |
| ICMP | 1.1.1.1 | Check 6 |
| UDP | 10.20.20.254:53 | Check 7 — DNS query to Unbound |
| TCP | 89.149.225.137:443 | Check 8 |
| TCP | other public addresses on 443 and 80 | Outbound HTTPS/HTTP during Windows Update |
| UDP | 51.145.123.29:123 | NTP to an external server — the Windows default time source, replaced in Phase 06 |
| UDP | 10.20.20.254:137 | NetBIOS name query to FW01 |

**Observation:** the log shows traffic the lab did not configure deliberately — NTP to an external server and NetBIOS name queries. This is recorded as input for the restrictive policy in Phase 13 (LL-011).

## Output

```text
PS> hostname
DC01

PS> Get-NetIPConfiguration

InterfaceAlias       : Ethernet0
InterfaceIndex       : 3
InterfaceDescription : Intel(R) 82574L Gigabit Network Connection
NetProfile.Name      : Network
IPv4Address          : 10.20.20.10
IPv6DefaultGateway   :
IPv4DefaultGateway   : 10.20.20.254
DNSServer            : 10.20.20.254

PS> Test-NetConnection 10.20.20.254

ComputerName           : 10.20.20.254
RemoteAddress          : 10.20.20.254
InterfaceAlias         : Ethernet0
SourceAddress          : 10.20.20.10
PingSucceeded          : True
PingReplyDetails (RTT) : 0 ms

PS> Test-NetConnection 1.1.1.1

ComputerName           : 1.1.1.1
RemoteAddress          : 1.1.1.1
InterfaceAlias         : Ethernet0
SourceAddress          : 10.20.20.10
PingSucceeded          : True
PingReplyDetails (RTT) : 21 ms

PS> Resolve-DnsName opnsense.org -Server 10.20.20.254

Name                                           Type   TTL   Section    IPAddress
----                                           ----   ---   -------    ---------
opnsense.org                                   AAAA   900   Answer     2001:1af8:2050:a001:1::1
opnsense.org                                   A      900   Answer     89.149.225.137

PS> Test-NetConnection opnsense.org -Port 443

ComputerName     : opnsense.org
RemoteAddress    : 89.149.225.137
RemotePort       : 443
InterfaceAlias   : Ethernet0
SourceAddress    : 10.20.20.10
TcpTestSucceeded : True
```
