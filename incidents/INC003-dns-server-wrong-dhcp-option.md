# INC003 — DNS failure on a workstation

| | |
|---|---|
| **Date** | 2026-12-15 (Phase 19) |
| **Type** | Simulated: a wrong DNS server set by hand on the workstation's DHCP reservation |
| **Affected** | WKS-002 and its user `fiona.grant` |
| **Impact** | After a restart, both network drives disconnected and user Group Policy failed; WKS-001 was not affected |
| **OSI layer** | Layer 7 — DNS, configured through DHCP; layers 3 and 4 to the DC were proven to work |
| **Related** | [Phase 19 validation](../evidence/phase-19-incidents/validation.md), [INC002](INC002-apipa-dhcp-relay.md) (another DHCP-delivered fault), LL-113, LL-114, LL-115 |

## Issue

A Finance user on WKS-002 cannot open the network drives after a restart. **The fault was simulated.**

## Before

- WKS-002 as `fiona.grant`: DNS server 10.20.20.10; `dc01` and an external name resolve; `P:` and `T:` status `OK`; both user GPOs applied (as reported).
- DHCP on DC01, scope 10.20.10.0 (USERS): options 003 = 10.20.10.254, 006 = 10.20.20.10, 015 = `ad.paknaoo.test`, 051 = 691200 (8 days). Reservations 10.20.10.100 (WKS-001) and 10.20.10.101 (WKS-002), with no options of their own.

## The fault

A DNS server "typo" on the WKS-002 reservation only, so that the management station kept working:

```text
PS> Invoke-Command DC01 { Set-DhcpServerv4OptionValue -ReservedIP 10.20.10.101 -OptionId 6 -Value 10.20.20.11 }
10.20.20.11 is not a valid DNS server.
    + FullyQualifiedErrorId : WIN32 87,Set-DhcpServerv4OptionValue
PS> Invoke-Command DC01 { Set-DhcpServerv4OptionValue -ReservedIP 10.20.10.101 -DnsServer 10.20.20.11 -Force; … }
resv .101 opt 6 | 10.20.20.11
resv .100 check done
```

The first attempt was refused and changed nothing (LL-113). WKS-002 was then restarted: boot 10:38:00, new lease 10:38:10 with DNS server 10.20.20.11.

## Symptoms

As `fiona.grant` on WKS-002 at 10:43:

- `net use`: `P:` and `T:` `Disconnected`; `Test-Path T:\` → `False`.
- `Resolve-DnsName` for `dc01` and `fs01`: *This operation returned because the timeout period expired*.
- `gpupdate /target:user`: *The processing of Group Policy failed because of lack of network connectivity to a domain controller.* System log: event 1129 at 10:40:10 (twice) and at 10:50:44.

The message names connectivity to a domain controller, yet the next step shows the DC reachable on TCP 445. The real cause is name resolution.

## Investigation

1. `Test-NetConnection 10.20.20.10 -Port 445` → `True`: layers 3 and 4 to the DC work.
2. `Resolve-DnsName dc01… -Server 10.20.20.10` → 10.20.20.10: the DNS service on DC01 works.
3. `Get-DnsClientServerAddress` → 10.20.20.11; `ipconfig /all` shows the lease from DHCP server 10.20.20.10 with DNS server 10.20.20.11.
4. FW01 Live View, source 10.20.10.101 ([screenshot](screenshots/INC003_fw01_liveview_block_dns.png)): UDP to 10.20.20.11:53 blocked by `BLOCK: USERS default deny`, `rulenr 102` — the client was querying an address where no DNS server exists. The screenshot shows entries at 10:47:57–10:48:01; the last entry before the fix was at 10:51 (as reported).
5. On DC01, a reservation-level option 006 on 10.20.10.101 overrides the scope value for WKS-002.
6. The Group Policy operational log could not be used as the user: `-FilterHashtable` returned *No events were found*, while `-LogName` on the same log returned *Attempted to perform an unauthorized operation* (LL-114).

## OSI layer

Layer 7 — DNS, with the wrong server delivered by DHCP. Routing and TCP to the DC worked (step 1).

## Root cause

A wrong value in DHCP option 006 on the WKS-002 reservation (simulated typo): the client asked 10.20.20.11, which runs no DNS server, so it could not locate the domain controller or the file server by name.

## Resolution

```text
PS> Invoke-Command DC01 { Remove-DhcpServerv4OptionValue -ReservedIP 10.20.10.101 -OptionId 6; … }
resv .101 options left: 0
scope opt 6 | 10.20.20.10
```

Then WKS-002 was restarted.

## Validation

| Check | Command / source | Expected | Result |
|---|---|---|---|
| Lease and DNS server | `ipconfig /all` on WKS-002 | DNS 10.20.20.10 | PASS — lease 10:54:52, DNS server 10.20.20.10 |
| Name resolution | `Resolve-DnsName` | Both names | PASS — `dc01` → 10.20.20.10, `fs01` → 10.20.20.20 |
| Drives | `net use`; `Test-Path T:\` | `OK`, `True` | PASS |
| User Group Policy | `gpupdate /target:user`; `gpresult /r /scope user` | Both GPOs | PASS — *User Policy update has completed successfully*; applied 10:56:00, GPO-USR-Screen-Lock and GPO-USR-Drive-Mappings |

**Side finding:** during the fault `gpresult /r` reported *Last time Group Policy was applied: 15/12/2026 at 10:40:10* and listed both GPOs, while the System log has 1129 (failed processing) at exactly 10:40:10. The time in `gpresult` is the last processing attempt, not proof of success (LL-115). The GPO list probably came from the previous successful processing; this was not checked. At 10:50:44 a 1501 (*processed successfully, no changes*) appeared next to a 1129, while `gpupdate` reported failure; not explained.

## Follow-up

- **Help desk check order** for "drives gone after a restart": DNS server on the client → name resolution → TCP to the DC → resolution against the DC directly → where the DNS server came from (`ipconfig /all`) → scope and reservation options.
- **A reservation option overrides the scope option** silently; the reservation list should be checked for options when one client behaves differently from the rest.
- **As a standard user,** confirm that a log is readable before trusting *No events were found* (LL-114).
