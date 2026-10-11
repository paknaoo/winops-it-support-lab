# Design Decisions

## D-001 - Lab management from the host via the MGMT segment only

**Context:** OPNsense GUI must be reachable before any lab workstation exists (WKS-001 is built in phase 9), while rules and DHCP relay are configured earlier.

**Decision:** The host has a virtual adapter only on VMnet15 (MGMT, 10.20.40.1). USERS, SERVERS and BACKUP have no host adapter. In OPNsense the LAN interface is assigned to MGMT, so the default anti-lockout rule protects GUI access there.

**Alternatives considered:** Temporary host adapter on USERS - rejected: exposes the firewall GUI on the user segment and lets the host bypass the firewall into a production-like network.

**Consequences:** Management plane is separated from users. Host traffic into other segments is subject to firewall rules. MGMT is shared later with PRTG01 (repo 2) and WAZUH01 (repo 3).

## D-002 - Named host-only VMnets for all lab segments, host adapter only on MGMT

**Context:** VMware Workstation on Windows supports only VMnet0-19, and VMnet1, VMnet8, VMnet10 and VMnet11 are already in use (VMware defaults and other labs on the same host); VMnet12-15 are used for this lab. Unnamed VMnets make adapter mapping error-prone across six VMs.

**Decision:** Each segment is a host-only VMnet renamed with a `winops-` prefix: VMnet12 `winops-users` (10.20.10.0/24), VMnet13 `winops-servers` (10.20.20.0/24), VMnet14 `winops-backup` (10.20.30.0/24), VMnet15 `winops-mgmt` (10.20.40.0/24). Only `winops-mgmt` has a host virtual adapter (D-001). VMware DHCP is disabled on all four. WAN stays on VMnet8 (NAT).

**Alternatives considered:** VMware LAN Segments for USERS, SERVERS and BACKUP - rejected: two different mechanisms in one lab, subnets not recorded in VMware, and MGMT would still need a VMnet.

**Consequences:** The whole lab topology is visible in one place (Virtual Network Editor). The `winops-` prefix separates this lab from other labs on the host. Four VMnets consumed; VMnet16-19 remain free.
