# Phase 05 — AD DS and DNS: validation

**Date:** 2026-10-17 · **Host:** DC01 — first domain controller of `ad.paknaoo.test`

## Checks

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | Domain created | `Get-ADDomain` — [screenshot](screenshots/phase05_dc01_get_addomain.png) | `ad.paknaoo.test`, NetBIOS `PAKNAOO`, PDC emulator DC01 | PASS |
| 2 | Forest created | `Get-ADForest` — [screenshot](screenshots/phase05_dc01_validation_1.png) | `ad.paknaoo.test`, schema master DC01 | PASS |
| 3 | AD services running | `Get-Service ADWS, KDC, Netlogon, DNS` | All `Running` | PASS |
| 4 | SYSVOL and NETLOGON shared | `Get-SmbShare` | Both shares present | PASS |
| 5 | DC01 DNS client | `Get-DnsClientServerAddress` — [screenshot](screenshots/phase05_dc01_dns_config.png) | 10.20.20.10, 127.0.0.1 | PASS |
| 6 | Forwarder to Unbound, root hints off | `Get-DnsServerForwarder` — [screenshot](screenshots/phase05_dc01_forwarder.png) | 10.20.20.254, `UseRootHint : False` | PASS |
| 7 | DNS zones | `Get-DnsServerZone` — [screenshot](screenshots/phase05_dc01_dns_config.png) | Forward zone, `_msdcs` and four reverse zones, all AD-integrated | PASS |
| 8 | Forward lookup | `Resolve-DnsName dc01.ad.paknaoo.test` | A 10.20.20.10 | PASS |
| 9 | Reverse lookup | `Resolve-DnsName 10.20.20.10` | PTR `DC01.ad.paknaoo.test` | PASS |
| 10 | DC locator record | `Resolve-DnsName _ldap._tcp.dc._msdcs.ad.paknaoo.test -Type SRV` | `dc01.ad.paknaoo.test`, port 389 | PASS |
| 11 | External resolution through the forwarder | `Resolve-DnsName opnsense.org` | A record returned | PASS |
| 12 | SYSVOL initialised | `Get-WinEvent -LogName 'DFS Replication'` — [screenshot](screenshots/phase05_dc01_dfsr_events.png) | Event 4602 | PASS |
| 13 | DC health | `dcdiag /q` | No failed tests | FAIL (explained) on 2026-10-17 — only `DFSREvent`, caused by events logged during promotion; see [analysis](#dcdiag-dfsrevent). PASS on re-run 2026-10-22 |

Checks 2–4 and 8–11 and the `dcdiag` output are in one console [screenshot](screenshots/phase05_dc01_validation_1.png).

**Note on check 6:** the [DNS configuration screenshot](screenshots/phase05_dc01_dns_config.png) shows `UseRootHint : True` straight after promotion. Root hints were then disabled (D-011, LL-015); the [forwarder screenshot](screenshots/phase05_dc01_forwarder.png) shows the final state.

**Note on check 8:** DC01 also registers an AAAA record with its link-local IPv6 address. IPv6 stays enabled in Windows on a domain controller; the lab is IPv4-only at the network level (D-004).

## dcdiag DFSREvent

`dcdiag /q` reported one failed test:

```text
PS> dcdiag /q
There are warning or error events within the last 24 hours after the SYSVOL has been shared.
Failing SYSVOL replication problems may cause Group Policy problems.
......................... DC01 failed test DFSREvent
```

The DFSREvent test reports any warning or error in the DFS Replication log from the last 24 hours. It does not test the current state. The log timeline:

| Time | Event ID | Level | Meaning |
|---|---|---|---|
| 13:18:47 | 1202 | Error | DFS Replication could not contact a domain controller — logged after the AD DS role was installed, before promotion |
| 13:43–13:44 | 1006, 1008, 1002, 1004, 1314, 6102, 1206, 8000 | Information | Service start and configuration during promotion |
| 13:44:48 | 6016 | Warning | Configuration could not yet be updated in AD — AD DS was still starting |
| 13:44:48 | 4602 | Information | SYSVOL initialised |
| 13:49:49 | 6018 | Information | Configuration updated in AD — the 6016 warning resolved itself |

**Assessment:** both non-informational events predate a working AD DS, and the 6016 warning is followed by 6018 five minutes later. SYSVOL is initialised and shared (checks 4 and 12). The failure reflects promotion-time events, not a current fault (LL-014). `dcdiag /q` is re-run at the start of Phase 07, when these events are older than 24 hours; a clean result closes check 13.

**Re-run, 2026-10-22:** `dcdiag /q` returned no output, meaning no test failed ([screenshot](../phase-07-ou-groups-users/screenshots/phase07_dc01_dcdiag_clean.png)). The promotion events had left the 24-hour window, which confirms the assessment above.

```text
PS> dcdiag /q
PS>
```

## Output

```text
PS> Get-ADDomain | Select-Object DNSRoot, NetBIOSName, PDCEmulator, DomainMode

DNSRoot         NetBIOSName PDCEmulator          DomainMode
-------         ----------- -----------          ----------
ad.paknaoo.test PAKNAOO     DC01.ad.paknaoo.test Windows2025Domain

PS> Get-ADForest | Select-Object Name, ForestMode, SchemaMaster

Name            ForestMode        SchemaMaster
----            ----------        ------------
ad.paknaoo.test Windows2025Forest DC01.ad.paknaoo.test

PS> Get-Service ADWS, KDC, Netlogon, DNS | Format-Table Name, Status

Name     Status
----     ------
ADWS     Running
DNS      Running
KDC      Running
Netlogon Running

PS> Get-SmbShare | Where-Object Name -in 'SYSVOL','NETLOGON'

Name     ScopeName Path                                           Description
----     --------- ----                                           -----------
NETLOGON *         C:\WINDOWS\SYSVOL\sysvol\ad.paknaoo.test\SCRIPTS Logon server share
SYSVOL   *         C:\WINDOWS\SYSVOL\sysvol                       Logon server share

PS> Get-DnsClientServerAddress -InterfaceAlias Ethernet0 -AddressFamily IPv4

InterfaceAlias Interface Address ServerAddresses
               Index     Family
-------------- --------- ------- ---------------
Ethernet0              3 IPv4    {10.20.20.10, 127.0.0.1}

PS> Get-DnsServerForwarder

UseRootHint        : False
Timeout(s)         : 3
EnableReordering   : True
IPAddress          : 10.20.20.254
ReorderedIPAddress : 10.20.20.254

PS> Get-DnsServerZone

ZoneName               ZoneType IsAutoCreated IsDsIntegrated IsReverseLookupZone IsSigned
--------               -------- ------------- -------------- ------------------- --------
_msdcs.ad.paknaoo.test Primary  False         True           False               False
0.in-addr.arpa         Primary  True          False          True                False
10.20.10.in-addr.arpa  Primary  False         True           True                False
127.in-addr.arpa       Primary  True          False          True                False
20.20.10.in-addr.arpa  Primary  False         True           True                False
255.in-addr.arpa       Primary  True          False          True                False
30.20.10.in-addr.arpa  Primary  False         True           True                False
40.20.10.in-addr.arpa  Primary  False         True           True                False
ad.paknaoo.test        Primary  False         True           False               False

PS> Resolve-DnsName dc01.ad.paknaoo.test

Name                 Type TTL  Section  IPAddress
----                 ---- ---  -------  ---------
DC01.ad.paknaoo.test AAAA 1200 Question fe80::4d1f:d23b:94a8:2f42
DC01.ad.paknaoo.test A    1200 Question 10.20.20.10

PS> Resolve-DnsName 10.20.20.10

Name                     Type TTL  Section  NameHost
----                     ---- ---  -------  --------
10.20.20.10.in-addr.arpa PTR  1200 Question DC01.ad.paknaoo.test

PS> Resolve-DnsName _ldap._tcp.dc._msdcs.ad.paknaoo.test -Type SRV

Name                                 Type TTL Section NameTarget           Priority Weight Port
----                                 ---- --- ------- ----------           -------- ------ ----
_ldap._tcp.dc._msdcs.ad.paknaoo.test SRV  600 Answer  dc01.ad.paknaoo.test 0        100    389

PS> Resolve-DnsName opnsense.org

Name         Type TTL Section IPAddress
----         ---- --- ------- ---------
opnsense.org AAAA 899 Answer  2001:1af8:2050:a001:1::1
opnsense.org A    899 Answer  89.149.225.137
```
