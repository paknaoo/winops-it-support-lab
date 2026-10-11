# Architecture

> Living document — extended as each phase is built and validated.

## Virtual networks

All lab segments are host-only VMnets in VMware Workstation Pro 25H2, named with a `winops-` prefix to separate them from other labs on the same host (D-002). OPNsense (FW01) routes between them and provides the default gateway `.254` in each segment.

| Segment | VMnet | Name | Subnet | Gateway | Host adapter | VMware DHCP | Purpose |
|---|---|---|---|---|---|---|---|
| WAN | VMnet8 | (VMware NAT) | 192.168.126.0/24 | 192.168.126.2 (VMware NAT) | Yes | Enabled | Internet access for FW01 |
| USERS | VMnet12 | `winops-users` | 10.20.10.0/24 | 10.20.10.254 | No | Disabled | Workstations |
| SERVERS | VMnet13 | `winops-servers` | 10.20.20.0/24 | 10.20.20.254 | No | Disabled | DC01, FS01 |
| BACKUP | VMnet14 | `winops-backup` | 10.20.30.0/24 | 10.20.30.254 | No | Disabled | FS01 → BK01 backup traffic only |
| MGMT | VMnet15 | `winops-mgmt` | 10.20.40.0/24 | 10.20.40.254 | Yes — host 10.20.40.1 | Disabled | Host management access (D-001); monitoring and security tooling later |

Only MGMT has a host virtual adapter, so the host cannot bypass the firewall to reach USERS, SERVERS or BACKUP (D-001).

> Gateway addresses `.254` are the planned FW01 interface addresses and are validated in Phase 02.
