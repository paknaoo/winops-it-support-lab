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

## FW01 — OPNsense

| Property | Value |
|---|---|
| Hostname | `FW01.ad.paknaoo.test` |
| Version | OPNsense 26.7.7 |
| Resources | 2 GB RAM, 2 vCPU, 20 GB thin disk, BIOS |
| File system | UFS (D-003) |
| Network adapters | 5 × vmxnet3, static MAC addresses |
| IP version | IPv4 only (D-004) |
| DNS | Unbound, recursive from the root servers (D-005) |
| DHCP | None on FW01 — Dnsmasq disabled (D-006); DHCP relay to DC01 from Phase 08 |

### Interfaces

Interfaces are assigned by MAC address because FreeBSD's `vmxN` order does not follow the `.vmx` adapter order (LL-003).

| OPNsense interface | Description | Device | MAC | IPv4 | VMware network |
|---|---|---|---|---|---|
| WAN | WAN | vmx0 | 00:50:56:3F:9E:8F | DHCP (192.168.126.137/24), gateway 192.168.126.2 | VMnet8 (NAT) |
| LAN | MGMT | vmx2 | 00:50:56:2A:6D:F1 | 10.20.40.254/24 | VMnet15 `winops-mgmt` |
| OPT1 | USERS | vmx3 | 00:50:56:2E:1D:20 | 10.20.10.254/24 | VMnet12 `winops-users` |
| OPT2 | SERVERS | vmx4 | 00:50:56:3B:94:A8 | 10.20.20.254/24 | VMnet13 `winops-servers` |
| OPT3 | BACKUP | vmx1 | 00:50:56:39:05:F3 | 10.20.30.254/24 | VMnet14 `winops-backup` |

MGMT is the OPNsense LAN interface, so the default anti-lockout rule protects web GUI access from the host (D-001).

### Firewall policy (build stage)

The current rules are temporary and exist only to allow the lab to be built (D-007). They are replaced by an alias-based restrictive policy in Phase 13.

| Interface | Rules | Until |
|---|---|---|
| MGMT | Default LAN allow rule (and anti-lockout) | Phase 13 |
| USERS | `TEMP-BUILD:` pass, source USERS net → any, logged | Phase 13 |
| SERVERS | `TEMP-BUILD:` pass, source SERVERS net → any, logged | Phase 13 |
| BACKUP | None — default block | Phase 16 |
| WAN | None — default block | — |

Outbound internet access uses automatic Source NAT: all lab networks are translated to the WAN interface address.

## DC01 — domain controller

| Property | Value |
|---|---|
| Hostname | `DC01.ad.paknaoo.test` |
| OS | Windows Server 2025 Standard Evaluation, Server Core |
| Resources | 2 GB RAM, 2 vCPU, 60 GB thin NVMe disk, UEFI with Secure Boot |
| Network | e1000e (Intel 82574L) on `winops-servers`, MAC 00:50:56:23:6A:A6 |
| IPv4 | 10.20.20.10/24, gateway 10.20.20.254 |
| Roles | AD DS, DNS Server (Phase 05) |
| DNS client | 10.20.20.10, then 127.0.0.1 (D-013) |
| Management | Remote management enabled; remote desktop disabled |
| Time | PDC emulator, syncs from `0/1/2.pool.ntp.org` (D-014); VMware time synchronisation fully disabled (D-009, D-015) |

The e1000e adapter was chosen because Windows Setup includes its driver; vmxnet3 would need the VMware Tools driver during installation.

IPv6 remains enabled in Windows on DC01, as Microsoft does not support disabling it on domain controllers. The lab is IPv4-only at the network level (D-004).

**Recovery:** DC01 is not restored from VMware snapshots once the domain has members. A snapshot restore rolls the AD database back in time: every change since the snapshot is lost, including computer account password changes, which breaks the secure channel of domain members; with more than one DC it also causes USN rollback. Until the first domain join in Phase 09 a single temporary snapshot, `DC01-phase06-temp-pre-join`, is kept as a safety net (D-016); it is deleted before WKS-001 joins. From then on DC01 is protected by System State backup (Phase 17).

## Active Directory

| Property | Value |
|---|---|
| Forest / domain | `ad.paknaoo.test` (single domain) |
| NetBIOS name | `PAKNAOO` |
| Functional level | Windows2025Forest / Windows2025Domain |
| Domain controllers | DC01 — PDC emulator and schema master (single DC, holds all FSMO roles) |
| Built-in Administrator | `PAKNAOO\Administrator`, kept as a break-glass account; named `adm-` accounts exist from Phase 07, with rights from Phase 14 |

### OU structure

```text
ad.paknaoo.test
└── PAKNAOO
    ├── Users
    │   ├── Management       2 users
    │   ├── Finance          4 users
    │   ├── Sales            6 users
    │   ├── Operations       6 users
    │   ├── HR               3 users
    │   └── IT               4 users
    ├── Admin Accounts       adm- accounts (D-019)
    ├── Computers
    │   ├── Workstations     default for new computers (D-018)
    │   └── Servers
    ├── Groups
    │   ├── Security
    │   └── Distribution
    ├── Service Accounts
    └── Disabled Objects     leavers
```

All 17 OUs are protected from accidental deletion (D-017). The structure is created by [`scripts/07-New-ADStructure.ps1`](../scripts/07-New-ADStructure.ps1) (D-020).

### Naming conventions

| Object | Convention | Example |
|---|---|---|
| User | `firstname.lastname`, UPN `@ad.paknaoo.test` | `fiona.grant` |
| Admin account | `adm-firstname.lastname` | `adm-sophie.clarke` |
| Workstation | `WKS-###` | `WKS-001` |
| Global group | `GG_<DEPARTMENT>` | `GG_FINANCE` |
| Domain local group | `DL_FS_<share>_<access>` (Phase 12) | `DL_FS_FINANCE_RW` |
| Distribution group | `DG_<name>` | `DG_ALL_STAFF` |

### Groups and access model

Access follows AGDLP: **A**ccounts → **G**lobal groups → **D**omain **L**ocal groups → **P**ermissions. Domain local groups are created with the resources they protect in Phase 12 (D-021).

| Group | Scope / type | Members |
|---|---|---|
| `GG_MANAGEMENT`, `GG_FINANCE`, `GG_SALES`, `GG_OPERATIONS`, `GG_HR`, `GG_IT` | Global, security | Users of each department |
| `GG_IT_HELPDESK` | Global, security | Help desk role; delegated rights in Phase 14 |
| `DG_ALL_STAFF` | Universal, distribution | All 25 current staff |

### Account lifecycle

- **Joiner:** account in the department OU, member of `GG_<department>` and `DG_ALL_STAFF`, must change password at first logon.
- **Admin:** separate `adm-` account in Admin Accounts, no standing privileged group membership (D-019).
- **Leaver:** account disabled, moved to Disabled Objects and removed from all groups, but not deleted, so its SID and history remain available for audit. `peter.dunn` is created by the Phase 07 script directly in this end state.

## DNS

Resolution chain: domain members → DC01 (AD-integrated DNS) → Unbound on FW01 (recursive) → root servers.

| Zone | Type | Replication | Purpose |
|---|---|---|---|
| `ad.paknaoo.test` | Forward, AD-integrated | Promotion default | Domain records |
| `_msdcs.ad.paknaoo.test` | Forward, AD-integrated | Promotion default | DC locator records |
| `10.20.10.in-addr.arpa` | Reverse, AD-integrated | Forest | USERS (D-012) |
| `20.20.10.in-addr.arpa` | Reverse, AD-integrated | Forest | SERVERS (D-012) |
| `30.20.10.in-addr.arpa` | Reverse, AD-integrated | Forest | BACKUP (D-012) |
| `40.20.10.in-addr.arpa` | Reverse, AD-integrated | Forest | MGMT (D-012) |

External names are sent only to the forwarder 10.20.20.254 (Unbound on FW01); root hints are disabled (D-011).

## DHCP

| Property | Value |
|---|---|
| Server | DC01 (10.20.20.10), authorised in AD |
| Relay | FW01, interface USERS → 10.20.20.10, agent information off (D-022) |
| Scope | USERS 10.20.10.0/24, range .100–.199, lease 8 days (D-024) |
| Options | 3 Router 10.20.10.254 · 6 DNS 10.20.20.10 (D-025) · 15 Domain `ad.paknaoo.test` |
| DNS registration | As `PAKNAOO\svc-dhcp-dns`; zones accept secure updates only (D-023) |

USERS address plan: .1–.99 static and reservations, .100–.199 DHCP, .254 gateway. SERVERS, BACKUP and MGMT use static addresses.

## Service accounts

| Account | OU | Used for | Groups | Notes |
|---|---|---|---|---|
| `svc-dhcp-dns` | Service Accounts | DHCP dynamic DNS updates (D-023) | None | Password never expires, cannot be changed by the user; rotated manually together with the DHCP credential |

## Time

Hierarchy: `pool.ntp.org` (three peers) → DC01, PDC emulator, reliable time source → domain members (`NT5DS`). See D-014.

VMware does not set the time of DC01 at all (D-015).

## Lab operation

- Start order: FW01 → DC01 → other servers → workstations.
- At the start of each session: `w32tm /resync` on DC01.
- Shut down cleanly (`Stop-Computer`); never suspend a VM.

## Known gaps

- The web GUI currently listens on all interfaces. Restricting it to MGMT is part of the firewall policy in Phase 13.
- USERS, SERVERS and MGMT have permissive allow rules during the build (D-007).
