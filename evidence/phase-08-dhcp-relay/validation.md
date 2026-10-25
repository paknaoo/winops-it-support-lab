# Phase 08 — DHCP and relay: validation

**Date:** 2026-10-22 · **Hosts:** DC01 (DHCP server), FW01 (DHCP relay)

The server and relay configuration is validated here. A lease can only be tested with a client in USERS, so end-to-end checks are tracked as [deferred checks](#deferred-checks) and closed at the start of Phase 09.

## Checks

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | DHCP service running | `Get-Service DHCPServer` | `Running` | PASS |
| 2 | Server authorised in AD | `Get-DhcpServerInDC` | 10.20.20.10, `dc01.ad.paknaoo.test` | PASS |
| 3 | Server state | `Get-DhcpServerSetting` | `IsAuthorized` and `IsDomainJoined` True | PASS |
| 4 | USERS scope | `Get-DhcpServerv4Scope` | 10.20.10.0/24, range .100–.199, active, lease 8 days | PASS |
| 5 | Scope options | `Get-DhcpServerv4OptionValue -ScopeId 10.20.10.0` | 3 Router 10.20.10.254, 6 DNS 10.20.20.10, 15 domain `ad.paknaoo.test` | PASS |
| 6 | Credentials for DNS updates | `Get-DhcpServerDnsCredential` | `PAKNAOO\svc-dhcp-dns` | PASS |
| 7 | Secure dynamic updates | `Get-DnsServerZone … DynamicUpdate` | `Secure` for `ad.paknaoo.test` and `10.20.10.in-addr.arpa` | PASS |
| 8 | Relay on FW01 | Services → DHCRelay — [screenshot](screenshots/phase08_opnsense_dhcrelay.png) | Destination DC01 10.20.20.10; relay on USERS enabled, status green | PASS |

Checks 1–7 are shown in one console [screenshot](screenshots/phase08_dc01_dhcp_validation.png).

**Note on check 5:** option 51 (lease time, 691200 seconds) is the 8-day lease from the scope, not a separately configured option.

**Note on check 8:** after the first save the relay status was red; the change only took effect after **Apply** (LL-022).

## Deferred checks

Closed on 2026-10-25 in Phase 09 with WKS-001. The first lease attempt failed because the firewall blocked the client's DHCP request; see [INC002](../../incidents/INC002-apipa-dhcp-relay.md).

| # | Check | Command | Expected | Status |
|---|---|---|---|---|
| D1 | Client receives a lease through the relay | WKS-001: `ipconfig /all` | Address in .100–.199, gateway 10.20.10.254, DNS 10.20.20.10, suffix `ad.paknaoo.test`, DHCP server 10.20.20.10 | PASS — 10.20.10.100 ([screenshot](../phase-09-wks001-domain-join/screenshots/phase09_wks001_prejoin_checks.png)) |
| D2 | Lease recorded on the server | DC01: `Get-DhcpServerv4Lease -ScopeId 10.20.10.0` | Lease for WKS-001 | PASS — 10.20.10.100, client ID 00-50-56-3a-15-9c, Active ([screenshot](../phase-09-wks001-domain-join/screenshots/phase09_dc01_dhcp_lease.png)) |
| D3 | Relay forwards to DC01 | Lease from D2 | The scope is in a different segment from DC01, so a lease can only be issued through the relay | PASS — functional (see note) |
| D4 | Client registered in DNS | `Resolve-DnsName wks-001.ad.paknaoo.test` and its PTR | A and PTR records | PASS — A 10.20.10.100, PTR `WKS-001.ad.paknaoo.test` ([screenshot](../phase-09-wks001-domain-join/screenshots/phase09_wks001_domain_join.png)) |

**Note on D3:** the check was planned as a log entry for the relay leg (FW01 → 10.20.20.10, UDP 67). The relay was confirmed in the Live View during the build, but that entry was not captured in a screenshot. The check is closed on functional evidence: DC01 has no interface in USERS, so it can only issue a lease from the USERS scope when a relay forwards the request with the USERS gateway address.

## Output

```text
PS> Get-Service DHCPServer | Select-Object Name, Status

Name       Status
----       ------
DHCPServer Running

PS> Get-DhcpServerInDC

IPAddress            DnsName
---------            -------
10.20.20.10          dc01.ad.paknaoo.test

PS> Get-DhcpServerSetting | Select-Object IsAuthorized, IsDomainJoined

IsAuthorized IsDomainJoined
------------ --------------
        True           True

PS> Get-DhcpServerv4Scope | Select-Object ScopeId, Name, StartRange, EndRange, SubnetMask, State, LeaseDuration

ScopeId       : 10.20.10.0
Name          : USERS
StartRange    : 10.20.10.100
EndRange      : 10.20.10.199
SubnetMask    : 255.255.255.0
State         : Active
LeaseDuration : 8.00:00:00

PS> Get-DhcpServerv4OptionValue -ScopeId 10.20.10.0 | Select-Object OptionId, Name, Value

OptionId Name            Value
-------- ----            -----
      51 Lease           {691200}
      15 DNS Domain Name {ad.paknaoo.test}
       3 Router          {10.20.10.254}
       6 DNS Servers     {10.20.20.10}

PS> Get-DhcpServerDnsCredential

UserName             DomainName
--------             ----------
svc-dhcp-dns         PAKNAOO

PS> Get-DnsServerZone ad.paknaoo.test, 10.20.10.in-addr.arpa | Select-Object ZoneName, DynamicUpdate

ZoneName              DynamicUpdate
--------              -------------
ad.paknaoo.test       Secure
10.20.10.in-addr.arpa Secure
```
