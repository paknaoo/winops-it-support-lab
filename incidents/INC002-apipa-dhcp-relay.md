# INC002 — New workstation gets an APIPA address: DHCP request blocked by the firewall

| | |
|---|---|
| **Date** | 2026-10-25 (Phase 09) |
| **Type** | Real fault during the build, not a simulation |
| **Affected** | WKS-001, first client in USERS |
| **Impact** | No IP address, so no domain join, no DNS and no internet; Windows setup (OOBE) could not continue |
| **OSI layer** | Layer 3/4 — firewall filtering policy |
| **Related** | [D-007](../docs/decisions.md), [D-022](../docs/decisions.md), [D-026](../docs/decisions.md), [LL-025](../docs/lessons-learned.md) |

## Issue

A new Windows 11 workstation in the USERS segment does not receive an IP address from DHCP.

## Symptoms

- Windows setup shows the network as **Unidentified network — No Internet** ([screenshot](screenshots/INC002_oobe_no_network.png)).
- `ipconfig /all` shows an automatic private (APIPA) address, no gateway and the IPv6 site-local placeholder DNS servers ([screenshot](screenshots/INC002_oobe_ipconfig_apipa.png)):

```text
   DHCP Enabled. . . . . . . . . . . : Yes
   Autoconfiguration IPv4 Address. . : 169.254.247.104(Preferred)
   Subnet Mask . . . . . . . . . . . : 255.255.0.0
   Default Gateway . . . . . . . . . :
   DNS Servers . . . . . . . . . . . : fec0:0:0:ffff::1%1
                                       fec0:0:0:ffff::2%1
                                       fec0:0:0:ffff::3%1
```

- The adapter is present, the driver works and DHCP is enabled, so the fault is not on the client.

## Investigation

1. **What APIPA means.** A 169.254.0.0/16 address is self-assigned when no DHCP server answers. The client sent requests; nothing came back.
2. **Is the server side ready?** The DHCP server, scope and relay had all been validated in [Phase 08](../evidence/phase-08-dhcp-relay/validation.md): service running and authorised, USERS scope active, relay on FW01 enabled with a green status. The break had to be on the path between the client and the relay.
3. **Follow the packet on FW01.** With the FW01 Live View filtered on port 67, `ipconfig /renew` was run on the client. Every request appeared — and was blocked ([screenshot](screenshots/INC002_fw01_liveview_dhcp_blocked.png)):

```text
USERS  In  UDP  0.0.0.0:68 -> 255.255.255.255:67  block  Default deny / state violation rule
```

4. **Did anything reach DC01?** No relay traffic from FW01 to 10.20.20.10:67 appeared. The request was dropped on the USERS interface before the relay could handle it.
5. **Why no pass rule matched.** The only pass rule on USERS was `TEMP-BUILD: USERS outbound during build`, with source **USERS net** (10.20.10.0/24). That restriction was deliberate (D-007): it stops traffic with spoofed source addresses.

## Root cause

A client without an address sends DHCPDISCOVER from source **0.0.0.0** to the broadcast address. 0.0.0.0 is not in USERS net, so the request matched no pass rule and fell through to the default deny. The source restriction that protects the segment against spoofing also excluded the one legitimate protocol that runs before a host has an address.

The DHCP server and relay were working as designed. The gap was in the firewall rule design: it assumed that every legitimate packet from USERS carries a USERS source address.

## Resolution

A permanent rule was added on USERS, **above** the TEMP-BUILD rule ([screenshot](screenshots/INC002_fw01_rule_dhcp_users.png)):

| Action | Interface | Direction | Protocol | Source | Destination | Log | Description |
|---|---|---|---|---|---|---|---|
| Pass | USERS | in | IPv4 UDP | any, port 68 | any, port 67 | Yes | `DHCP: client requests to relay (src 0.0.0.0)` |

The rule is limited to the DHCP client and server ports, so the exception to the source restriction is as narrow as possible. It is not a TEMP-BUILD rule: it stays in the restrictive policy of Phase 13 (D-026).

## Validation

| Check | Command / source | Expected | Result |
|---|---|---|---|
| Client receives a lease | `ipconfig /all` ([screenshot](screenshots/INC002_wks001_ipconfig_dhcp_ok.png)) | 10.20.10.100–199, gateway 10.20.10.254, DHCP and DNS server 10.20.20.10 | PASS — 10.20.10.100 |
| Lease recorded on the server | DC01: `Get-DhcpServerv4Lease -ScopeId 10.20.10.0` ([screenshot](screenshots/INC002_dc01_dhcp_lease.png)) | Active lease for client ID 00-50-56-3a-15-9c | PASS |
| Windows setup has a network | OOBE network page ([screenshot](screenshots/INC002_oobe_network_connected.png)) | Network `ad.paknaoo.test` — Connected | PASS |
| Client can reach the domain controller | `Test-NetConnection 10.20.20.10 -Port 389`, `tracert -d 10.20.20.10` | TCP connect succeeds; first hop 10.20.10.254 | PASS — see [Phase 09 validation](../evidence/phase-09-wks001-domain-join/validation.md) |

```text
   IPv4 Address. . . . . . . . . . . : 10.20.10.100(Preferred)
   Subnet Mask . . . . . . . . . . . : 255.255.255.0
   Default Gateway . . . . . . . . . : 10.20.10.254
   DHCP Server . . . . . . . . . . . : 10.20.20.10
   DNS Servers . . . . . . . . . . . : 10.20.20.10

PS> Get-DhcpServerv4Lease -ScopeId 10.20.10.0     # on DC01
IPAddress       : 10.20.10.100
ClientId        : 00-50-56-3a-15-9c
HostName        : DESKTOP-LCITEOB.ad.paknaoo.test
AddressState    : Active
LeaseExpiryTime : 11/2/2026 11:57:54 AM
```

The lease was issued under the setup-time computer name `DESKTOP-LCITEOB`; after renaming and joining, the same lease shows `WKS-001.ad.paknaoo.test`. The *Lease Obtained* date of 1890 in the setup-time `ipconfig` is a display artefact of the unset clock and time zone at that point (LL-026); the lease on DC01 has correct dates.

## Follow-up

- **D-026** records the DHCP rule as a permanent part of the USERS policy.
- **Phase 13:** the restrictive policy must also allow lease renewals, which clients send by unicast from their own address directly to 10.20.20.10:67, not through the relay.
- **Why it was quick to find:** the TEMP-BUILD rules and the default deny were logged from Phase 03, so the cause was visible on one screen of the Live View. Without logging, the same symptom would point equally at the client, the relay or the DHCP server.
