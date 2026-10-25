# Phase 03 — Routing and build-time firewall rules: validation

**Date:** 2026-10-15 · **Platform:** OPNsense 26.7.7 (FW01)

Phase 03 validates configuration only. Forwarding through FW01 could not be tested until end hosts existed, so end-to-end checks are tracked as [deferred checks](#deferred-checks) (D-008).

## Checks

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | Lab segments directly connected | System → Routes → Status — [screenshot](screenshots/phase03_routes_status.png) | 10.20.10.0/24 → vmx3 USERS, 10.20.20.0/24 → vmx4 SERVERS, 10.20.30.0/24 → vmx1 BACKUP, 10.20.40.0/24 → vmx2 MGMT, all flag `U` | PASS |
| 2 | Default route via WAN | System → Routes → Status — [screenshot](screenshots/phase03_routes_status.png) | `default` → 192.168.126.2, flags `UGS`, vmx0 WAN | PASS |
| 3 | TEMP-BUILD rule on SERVERS | Firewall → Rules → SERVERS — [screenshot](screenshots/phase03_rules_servers.png) | Pass, in, IPv4, source SERVERS net, any protocol and destination, description `TEMP-BUILD: SERVERS outbound during build` | PASS |
| 4 | TEMP-BUILD rule on USERS | Firewall → Rules → USERS — [screenshot](screenshots/phase03_rules_users.png) | Pass, in, IPv4, source USERS net, any protocol and destination, description `TEMP-BUILD: USERS outbound during build` | PASS |
| 5 | Logging enabled on the TEMP-BUILD rules | Proven by D4 and Phase 09 | Rule matches appear in the firewall log | PASS — SERVERS via D4; USERS on 2026-10-25 ([Live View](../phase-09-wks001-domain-join/screenshots/phase09_fw01_liveview_users_temp_build.png)) |
| 6 | Outbound NAT for all lab networks | Firewall → NAT → Source NAT — [screenshot](screenshots/phase03_source_nat_auto.png) | Mode automatic; BACKUP, MGMT, SERVERS and USERS networks translated to the WAN interface address | PASS |
| 7 | Unbound reachable from lab segments | Proven by D3 | DNS answer from 10.20.20.254 to a host in SERVERS | PASS (SERVERS, via D3) |

**Note on check 1:** each segment also has a host route to FW01's own `.254` address via `lo0` (flags `UHS`). These are created automatically for local interface addresses.

**Note on checks 5 and 7:** both settings were checked during the build but no screenshot was captured. They are proven functionally by the deferred checks: log entries for the TEMP-BUILD rule can only appear in Live View if logging is enabled (D4), and a DNS answer from 10.20.20.254 to DC01 shows that Unbound accepts queries from SERVERS (D3).

**Note on check 6:** automatic mode generates two rules: a static-port rule for ISAKMP (UDP 500) and a general rule. Both translate the same source networks, including loopback, to the WAN interface address.

## Deferred checks

All deferred checks are closed; Phase 03 is fully validated. Each check was closed with evidence from the phase named (D-008).

| # | Check | Phase | Command | Expected | Status |
|---|---|---|---|---|---|
| D1 | SERVERS → gateway | 04 | DC01: `Test-NetConnection 10.20.20.254` | `PingSucceeded : True` | PASS — 2026-10-15 |
| D2 | SERVERS → internet through source NAT | 04 | DC01: `Test-NetConnection 1.1.1.1` | `PingSucceeded : True` | PASS — 2026-10-15 |
| D3 | SERVERS → DNS through Unbound | 04 | DC01: `Resolve-DnsName opnsense.org -Server 10.20.20.254` | A record returned | PASS — 2026-10-15 |
| D4 | SERVERS traffic matched by the TEMP-BUILD rule | 04 | Firewall → Log Files → Live View | Pass entries from 10.20.20.10 with the TEMP-BUILD rule | PASS — 2026-10-15 |
| D5 | USERS ↔ SERVERS routed through FW01 | 09 | WKS-001: `tracert 10.20.20.10`; `Test-NetConnection 10.20.20.10 -Port 389` | First hop 10.20.10.254; `TcpTestSucceeded : True` | PASS — 2026-10-25 |

D1–D4 evidence: [Phase 04 validation](../phase-04-dc01-build/validation.md) (checks 5, 6, 7 and 9), [console screenshot](../phase-04-dc01-build/screenshots/phase04_dc01_validation.png), [Live View screenshot](../phase-04-dc01-build/screenshots/phase04_fw01_liveview_temp_build.png).

```text
PS> Test-NetConnection 10.20.20.254
SourceAddress          : 10.20.20.10
PingSucceeded          : True

PS> Test-NetConnection 1.1.1.1
SourceAddress          : 10.20.20.10
PingSucceeded          : True

PS> Resolve-DnsName opnsense.org -Server 10.20.20.254
Name                                           Type   TTL   Section    IPAddress
opnsense.org                                   A      900   Answer     89.149.225.137
```

D5 evidence: [Phase 09 validation](../phase-09-wks001-domain-join/validation.md) (checks 6 and 7), [console screenshot](../phase-09-wks001-domain-join/screenshots/phase09_wks001_prejoin_checks.png).

```text
PS> tracert -d 10.20.20.10

Tracing route to 10.20.20.10 over a maximum of 30 hops

  1    <1 ms    <1 ms    <1 ms  10.20.10.254
  2    <1 ms    <1 ms    <1 ms  10.20.20.10

Trace complete.

PS> Test-NetConnection 10.20.20.10 -Port 389
SourceAddress    : 10.20.10.100
TcpTestSucceeded : True
```
