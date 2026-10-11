# Phase 01 — VMware virtual networks: validation

**Date:** 2026-10-11 · **Platform:** VMware Workstation Pro 25H2 on the Windows host

## Checks

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | Four `winops-` networks exist with the planned subnets | Virtual Network Editor — [screenshot](screenshots/phase01_network_editor_after.png) | `winops-users` 10.20.10.0, `winops-servers` 10.20.20.0, `winops-backup` 10.20.30.0, `winops-mgmt` 10.20.40.0 (all /24) | PASS |
| 2 | VMware DHCP disabled on all four networks | Virtual Network Editor, DHCP column — [screenshot](screenshots/phase01_network_editor_after.png) | No DHCP on any `winops-` network | PASS |
| 3 | Host virtual adapter on MGMT only | `Get-NetAdapter -Name "VMware*"` | Adapter for VMnet15 present; no adapter for VMnet12, VMnet13 or VMnet14 | PASS |
| 4 | Host address on MGMT | `Get-NetIPAddress -InterfaceAlias "VMware Network Adapter VMnet15"` | 10.20.40.1/24 | PASS |
| 5 | WAN network (VMnet8 NAT) unchanged | NAT Settings — [screenshot](screenshots/phase01_vmnet8_nat_settings.png) | 192.168.126.0/24, gateway 192.168.126.2 | PASS |
| 6 | No overlap with networks already on the host | Virtual Network Editor — [screenshot](screenshots/phase01_network_editor_after.png) | No existing network in 10.20.0.0/16 | PASS — see note |

**Note on check 6:** the screenshot shows the other host networks 192.168.126.0 (VMnet8), 10.10.10.0 (`lan`) and 192.168.50.0 (`outside`). VMnet1 (192.168.81.0/24) is outside the visible part of the list; it was checked during the build session.

**Note on network type:** Virtual Network Editor lists host-only networks without a host virtual adapter as type *Custom*. This is expected for `winops-users`, `winops-servers` and `winops-backup`.

## Output

```text
PS> Get-NetAdapter -Name "VMware*" | Format-Table Name, InterfaceDescription, Status

Name                           InterfaceDescription                        Status
----                           --------------------                        ------
VMware Network Adapter VMnet8  VMware Virtual Ethernet Adapter for VMnet8  Up
VMware Network Adapter VMnet11 VMware Virtual Ethernet Adapter for VMnet11 Up
VMware Network Adapter VMnet15 VMware Virtual Ethernet Adapter for VMnet15 Up
VMware Network Adapter VMnet1  VMware Virtual Ethernet Adapter for VMnet1  Up
VMware Network Adapter VMnet10 VMware Virtual Ethernet Adapter for VMnet10 Up
```

No host adapters exist for VMnet12–14 (USERS, SERVERS, BACKUP). VMnet1 and VMnet8 are VMware defaults; VMnet10 and VMnet11 belong to other labs on the same host.

```text
PS> Get-NetIPAddress -InterfaceAlias "VMware Network Adapter VMnet15" -AddressFamily IPv4 |
    Format-Table InterfaceAlias, IPAddress, PrefixLength

InterfaceAlias                 IPAddress  PrefixLength
--------------                 ---------  ------------
VMware Network Adapter VMnet15 10.20.40.1           24
```
