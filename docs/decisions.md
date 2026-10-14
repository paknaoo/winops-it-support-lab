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

## D-003 - UFS instead of ZFS for OPNsense

**Context:** FW01 runs with 2 GB RAM. The OPNsense installer offers UFS and ZFS.

**Decision:** FW01 is installed on UFS.

**Alternatives considered:** ZFS - rejected: its memory cache (ARC) competes for the limited RAM, and its resilience features (checksumming, boot environments) add little on a single virtual disk whose configuration is recoverable from an XML backup.

**Consequences:** Lower memory overhead. Recovery relies on the configuration export and restore test planned for Phase 17, not on file system features. A VMware snapshot is used only as a rollback point during the build, not as a backup.

## D-004 - IPv4-only lab

**Context:** OPNsense enables IPv6 by default (Track Interface on internal interfaces). The firewall policy planned for Phase 13 is written for IPv4.

**Decision:** IPv6 Configuration Type is set to None on all five interfaces.

**Alternatives considered:** Dual-stack - rejected: a second address family would need its own rule set, and unmanaged IPv6 traffic could bypass the restrictive IPv4 rules.

**Consequences:** Smaller attack surface and simpler troubleshooting with one address family. Link-local `fe80::` addresses remain on the interfaces; this is expected and carries no routed traffic.

## D-005 - Unbound as a recursive resolver

**Context:** The lab DNS chain is DC01 → FW01 → internet. FW01 receives its WAN address from VMware NAT DHCP, which would otherwise supply upstream DNS servers.

**Decision:** Unbound resolves recursively from the root servers. "Allow DNS server list to be overridden by DHCP on WAN" is disabled and no DNS servers are configured in System → Settings → General. On WAN, "Block private networks" is disabled because the WAN itself sits in the private VMware NAT network (192.168.126.0/24); "Block bogon networks" stays enabled.

**Alternatives considered:** Forwarding to the DNS servers handed out by VMware NAT - rejected: the resolver would depend on the host's network and be harder to reason about during DNS incidents.

**Consequences:** The resolution path is fully under lab control and can be traced end to end. The first query for a name is slower (cold cache, full recursion); repeated queries are served from cache.

## D-006 - Dnsmasq disabled, no DHCP on FW01

**Context:** OPNsense ships with Dnsmasq DNS & DHCP. In this lab DHCP is served only by DC01, with a DHCP relay on FW01 for USERS (Phase 08).

**Decision:** Dnsmasq is disabled and has no DHCP ranges.

**Alternatives considered:** DHCP on FW01 - rejected: the lab is designed to practise Windows DHCP, failover of addressing to DC01 and relay troubleshooting (INC002).

**Consequences:** No risk of a competing DHCP server on any segment, and one less service listening on the firewall. DHCP relay is configured as a separate service in Phase 08.
