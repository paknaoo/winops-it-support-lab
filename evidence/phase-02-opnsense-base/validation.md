# Phase 02 — FW01 OPNsense base build: validation

**Date:** 2026-10-14 · **Platform:** OPNsense 26.7 (updated to 26.7.7) on VMware Workstation Pro 25H2

## Checks

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | VM hardware: five NICs on the correct networks | VM settings — [screenshot](screenshots/phase02_fw01_vm_hardware.png) | NAT, `winops-mgmt`, `winops-users`, `winops-servers`, `winops-backup`; 2 GB RAM, 2 vCPU, 20 GB disk | PASS |
| 2 | Each interface mapped to the correct segment by MAC | `ifconfig -a \| grep -E '^vmx\|ether\|inet '` — [screenshot](screenshots/phase02_opnsense_ifconfig_mac.png) | MAC and IPv4 on each `vmxN` match the [interface map](#interface-map) | PASS |
| 3 | Interface assignment and addressing | Console menu after assignment — [screenshot](screenshots/phase02_opnsense_console_interfaces.png) | LAN/MGMT 10.20.40.254, USERS 10.20.10.254, SERVERS 10.20.20.254, BACKUP 10.20.30.254, WAN via DHCP | PASS |
| 4 | Interfaces up, named, IPv4-only | Interfaces → Overview — [screenshot](screenshots/phase02_opnsense_interfaces_overview.png) | Five interfaces up; descriptions MGMT/USERS/SERVERS/BACKUP; IPv6 link type `none` | PASS |
| 5 | Web GUI reachable from the host via MGMT | `Test-NetConnection 10.20.40.254 -Port 443` | `TcpTestSucceeded : True`, source 10.20.40.1 on VMnet15 | PASS |
| 6 | Firmware updated | `opnsense-version` — [screenshot](screenshots/phase02_opnsense_version_ping.png) | 26.7.7 | PASS |
| 7 | WAN reaches the VMware NAT gateway | `ping -c 4 192.168.126.2` — [screenshot](screenshots/phase02_opnsense_version_ping.png) | 0% packet loss | PASS — 4/4, avg 0.326 ms |
| 8 | WAN reaches the internet | `ping -c 4 1.1.1.1` — [screenshot](screenshots/phase02_opnsense_version_ping.png) | 0% packet loss | PASS — 4/4, avg 22.500 ms |
| 9 | Recursive DNS through Unbound | `drill opnsense.org @127.0.0.1` — [screenshot](screenshots/phase02_opnsense_drill_unbound.png) | `NOERROR`, A record, server 127.0.0.1 | PASS — A 89.149.225.137 |
| 10 | No competing DHCP service | Services → Dnsmasq DNS & DHCP — [General](screenshots/phase02_dnsmasq_general_disabled.png), [DHCP ranges](screenshots/phase02_dnsmasq_dhcp_ranges_empty.png) | Enable unticked; no DHCP ranges | PASS |

**Note on check 3:** the console screenshot was taken straight after interface assignment, before the setup wizard and firmware update, so it still shows hostname `OPNsense.internal` and version 26.7. The final hostname and version are confirmed by checks 4 and 6.

**Note on check 4:** link-local `fe80::` addresses remain on interfaces with IPv6 disabled. This is expected (D-004).

**Note on check 10:** the Dnsmasq General page still shows MGMT in the Interface field and the default listen port 53053. Neither has any effect while the service is disabled.

## Interface map

The order of `ethernetN` entries in the `.vmx` file did not match the `vmxN` order in FreeBSD (LL-003). Interfaces were therefore assigned by MAC address, recorded before first boot.

| `.vmx` entry | VMware network | MAC | Expected | Actual | Role | IPv4 |
|---|---|---|---|---|---|---|
| ethernet0 | VMnet8 (NAT) | 00:50:56:3F:9E:8F | vmx0 | vmx0 | WAN | DHCP — 192.168.126.137/24, gateway .2 |
| ethernet1 | `winops-mgmt` | 00:50:56:2A:6D:F1 | vmx1 | **vmx2** | LAN = MGMT | 10.20.40.254/24 |
| ethernet2 | `winops-users` | 00:50:56:2E:1D:20 | vmx2 | **vmx3** | OPT1 = USERS | 10.20.10.254/24 |
| ethernet3 | `winops-servers` | 00:50:56:3B:94:A8 | vmx3 | **vmx4** | OPT2 = SERVERS | 10.20.20.254/24 |
| ethernet4 | `winops-backup` | 00:50:56:39:05:F3 | vmx4 | **vmx1** | OPT3 = BACKUP | 10.20.30.254/24 |

## Output

Host — management access (from the PowerShell transcript):

```text
PS> Test-NetConnection 10.20.40.254 -Port 443

ComputerName     : 10.20.40.254
RemoteAddress    : 10.20.40.254
RemotePort       : 443
InterfaceAlias   : VMware Network Adapter VMnet15
SourceAddress    : 10.20.40.1
TcpTestSucceeded : True
```

The connection leaves the host through VMnet15 with source 10.20.40.1, confirming management access via MGMT as designed in D-001.

FW01 shell — version and WAN reachability (transcribed from the console screenshot):

```text
root@FW01:~ # opnsense-version
OPNsense 26.7.7 (amd64)
root@FW01:~ # ping -c 4 192.168.126.2
--- 192.168.126.2 ping statistics ---
4 packets transmitted, 4 packets received, 0.0% packet loss
round-trip min/avg/max/stddev = 0.212/0.326/0.409/0.074 ms
root@FW01:~ # ping -c 4 1.1.1.1
--- 1.1.1.1 ping statistics ---
4 packets transmitted, 4 packets received, 0.0% packet loss
round-trip min/avg/max/stddev = 20.766/22.500/24.088/1.395 ms
```

FW01 shell — DNS resolution through Unbound (transcribed from the console screenshot):

```text
root@FW01:~ # drill opnsense.org @127.0.0.1
;; ->>HEADER<<- opcode: QUERY, rcode: NOERROR, id: 15869
;; flags: qr rd ra ; QUERY: 1, ANSWER: 1, AUTHORITY: 0, ADDITIONAL: 0
;; ANSWER SECTION:
opnsense.org.   900     IN      A       89.149.225.137
;; Query time: 365 msec
;; SERVER: 127.0.0.1
;; WHEN: Wed Oct 14 22:53:20 2026
```
