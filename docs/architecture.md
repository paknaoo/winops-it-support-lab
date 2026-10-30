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
| USERS | `DHCP: client requests to relay` — pass UDP any:68 → any:67, logged (permanent, D-026) | — |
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

**Recovery:** DC01 is not restored from VMware snapshots. A snapshot restore rolls the AD database back in time: every change since the snapshot is lost, including computer account password changes, which breaks the secure channel of domain members; with more than one DC it also causes USN rollback. The temporary snapshot allowed by D-016 was deleted before the first domain join in Phase 09. DC01 is protected by System State backup from Phase 17.

## FS01 — file server

| Property | Value |
|---|---|
| Hostname | `FS01.ad.paknaoo.test`, in `OU=Servers` (pre-staged, D-041) |
| OS | Windows Server 2025 Standard Evaluation, Server Core |
| Resources | 2 GB RAM, 2 vCPU, UEFI with Secure Boot; NVMe disks: 60 GB system, 40 GB data |
| Data volume | `D:`, NTFS, label *Data* — all shares (D-040) |
| Roles | File Server role service (`FS-FileServer`), Phase 12 |
| Network | Intel 82574L on `winops-servers`, MAC 00:50:56:30:7C:1F |
| IPv4 | 10.20.20.20/24, gateway 10.20.20.254, DNS 10.20.20.10 |
| Management | Remote management only from WKS-001 (D-035); remote desktop disabled |
| Time | From DC01 through the domain hierarchy; VMware time synchronisation disabled |
| GPOs | GPO-SRV-WinRM-Restriction, Default Domain Policy, GPO-Audit-Policy |

### File shares

Created by [`scripts/12-New-FileShares.ps1`](../scripts/12-New-FileShares.ps1), run from WKS-001 with `Invoke-Command -FilePath` (D-048).

| Share | Path | Mapped as | Share permissions | ABE |
|---|---|---|---|---|
| `\\FS01\Company` | `D:\Shares\Company` | `P:` for all staff | Authenticated Users Change, Administrators Full (D-044) | On (D-046) |
| `\\FS01\Departments` | `D:\Shares\Departments` | `T:` — the user's department folder (D-047) | Authenticated Users Change, Administrators Full (D-044) | On (D-046) |

```text
D:\Shares                      no inheritance from D:\; SYSTEM, Administrators Full
├── Company                    DL_FS_Company_RW
└── Departments                Authenticated Users: Read & Execute, this folder only
    ├── Management             DL_FS_Management_RW
    ├── Finance                DL_FS_Finance_RW, DL_FS_Finance_RO (read)
    ├── Sales                  DL_FS_Sales_RW
    ├── Operations             DL_FS_Operations_RW
    ├── HR                     DL_FS_HR_RW
    └── IT                     DL_FS_IT_RW
```

NTFS model for a data folder (D-045):

| Entry | Applies to | Rights | Effect |
|---|---|---|---|
| `DL_FS_<share>_RW` | This folder only | Read & Execute, Create files, Create folders (`RX,WD,AD`) | Users add content but cannot delete or rename the folder |
| `DL_FS_<share>_RW` | Subfolders and files only | Modify (`(OI)(CI)(IO)(M)`) | Full editing of the content |
| `DL_FS_<share>_RO` | Folder, subfolders and files | Read & Execute (`(OI)(CI)(RX)`) | Read only |
| SYSTEM, Administrators | Inherited from `D:\Shares` | Full Control | Administration and backup |

Firewall: the built-in rules *File and Printer Sharing (Restrictive) (SMB-In)* (Domain profile) and *File Server Remote Management (SMB-In)* (any profile) allow TCP 445. Limiting SMB to USERS clients is done on OPNsense (Phase 13).

## WKS-001 — administration workstation

| Property | Value |
|---|---|
| Hostname | `WKS-001.ad.paknaoo.test`, in `OU=Workstations` |
| OS | Windows 11 Enterprise Evaluation |
| Resources | 4 GB RAM, 2 vCPU, 64 GB thin NVMe disk, UEFI with Secure Boot, vTPM with partial encryption (D-027) |
| Network | Intel 82574L on `winops-users`, MAC 00:50:56:3A:15:9C; DHCP reservation 10.20.10.100 |
| Local administrator | `wksadmin` (D-028); password managed by Windows LAPS from Phase 14 |
| Time | From DC01 through the domain hierarchy; VMware time synchronisation disabled |
| Tools | RSAT: AD DS, DNS, DHCP, Group Policy; PowerShell Remoting to the servers |
| Role | Administration workstation and the single evidence collection point (D-030); the only source allowed to use WinRM on servers (D-035) |
| Firewall | GPO-WKS-Firewall, configured only in Advanced Security (D-039): all profiles on, inbound Block, drop logging, ICMP from 10.20.0.0/16 (D-036) |

## Evidence flow

```text
DC01, other servers ──WinRM (Copy-Item -FromSession)──▶ WKS-001  C:\Evidence
                                                          │
                                       VMware Shared Folder (WKS-001 only,
                                       enabled until next power off)
                                                          ▼
                                     host  D:\LabExchange\winops  (outside the repository)
                                                          │  manual copy
                                                          ▼
                                     repository  evidence-raw/   (git-ignored)
                                                          │  selection and sanitisation
                                                          ▼
                                     repository  evidence/       (committed)
```

Raw transcripts never enter `evidence/`; only trimmed output with shortened prompts does. `evidence/**/*.txt` is git-ignored as a safeguard (LL-016).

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
| Domain local group | `DL_FS_<share>_<RW\|RO>` | `DL_FS_Finance_RW` |
| Distribution group | `DG_<name>` | `DG_ALL_STAFF` |

### Groups and access model

Access follows AGDLP: **A**ccounts → **G**lobal groups → **D**omain **L**ocal groups → **P**ermissions. Domain local groups are created with the resources they protect (D-021) and are the only principals on the share ACLs (D-043).

| Group | Scope / type | Members |
|---|---|---|
| `GG_MANAGEMENT`, `GG_FINANCE`, `GG_SALES`, `GG_OPERATIONS`, `GG_HR`, `GG_IT` | Global, security | Users of each department |
| `GG_IT_HELPDESK` | Global, security | Help desk role; delegated rights in Phase 14 |
| `DG_ALL_STAFF` | Universal, distribution | All 25 current staff |
| `DL_FS_Company_RW` | Domain local, security | All six department `GG_*` groups |
| `DL_FS_<department>_RW` (×6) | Domain local, security | `GG_<DEPARTMENT>` |
| `DL_FS_Finance_RO` | Domain local, security | `GG_MANAGEMENT` |

Domain local groups are in `OU=Security,OU=Groups` and are created by [`scripts/12-New-FileShareGroups.ps1`](../scripts/12-New-FileShareGroups.ps1).

| Department (`GG_*`) | Company | Own department | Other departments |
|---|---|---|---|
| Management | Modify | Modify | Finance: read |
| Finance, Sales, Operations, HR, IT | Modify | Modify | No access, not visible (ABE) |

A membership change takes effect at the user's next logon (D-043).

### Account lifecycle

- **Joiner:** account in the department OU, member of `GG_<department>` and `DG_ALL_STAFF`, must change password at first logon.
- **Admin:** separate `adm-` account in Admin Accounts, no standing privileged group membership (D-019).
- **Leaver:** account disabled, moved to Disabled Objects and removed from all groups, but not deleted, so its SID and history remain available for audit. `peter.dunn` is created by the Phase 07 script directly in this end state.

## Group Policy

GPOs are created and linked with PowerShell; settings the GroupPolicy module cannot write are edited in GPMC (D-031). ADMX templates come from the Central Store in SYSVOL. The full configuration is in the [Phase 10 GPO report](../evidence/phase-10-gpo/reports/phase10_gpo_all.html).

| GPO | Linked to | Purpose |
|---|---|---|
| Default Domain Policy | Domain root | Password and lockout policy (D-032) |
| GPO-Audit-Policy | Domain root | Advanced audit, process command lines, Script Block Logging, 256 MB Security log (D-033) |
| Default Domain Controllers Policy | Domain Controllers | Unchanged |
| GPO-SRV-WinRM-Restriction | Servers (FS01), Domain Controllers | WinRM (TCP 5985/5986) blocked from every address except WKS-001 (D-035) |
| GPO-WKS-Security-Baseline | Workstations | Ten hardening settings and Windows Update (D-034) |
| GPO-WKS-Firewall | Workstations | Firewall profiles, drop logging, lab ICMP — Advanced Security only (D-036, D-039) |
| GPO-USR-Screen-Lock | Users | Password-protected screen saver after 600 s, not changeable (D-037) |
| GPO-USR-Drive-Mappings | Users | `P:` → `\\FS01\Company` for all; `T:` → own department folder, item-level targeting on `GG_*`, action Update (D-047) |

### Password and lockout policy

| Setting | Value |
|---|---|
| Minimum length | 14 characters, complexity on |
| Maximum age | None — no periodic expiry (NCSC guidance) |
| Minimum age / history | 1 day / 24 passwords |
| Lockout | 5 failed attempts → locked for 15 minutes; counter resets after 15 minutes; built-in Administrator included |

### Remote management access

| Layer | Control | State |
|---|---|---|
| Host firewall on servers and DC | GPO-SRV-WinRM-Restriction: Block 5985/5986 except from 10.20.10.100 | In place (Phase 10) |
| Network | OPNsense: WinRM to SERVERS only from WKS-001 | Planned (Phase 13) |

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

Reservation: 10.20.10.100 for WKS-001 (MAC 00-50-56-3a-15-9c), because the WinRM restriction depends on that address (D-035).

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

## Inputs for the Phase 13 firewall policy

Flows observed or required during the build, collected for the restrictive policy that replaces the TEMP-BUILD rules.

| From | To | Flow | Source |
|---|---|---|---|
| USERS (unaddressed clients) | relay on FW01 | DHCP UDP 68 → 67 — already a permanent rule | D-026, INC002 |
| USERS clients | DC01 | DHCP renewals by unicast, UDP 68 → 10.20.20.10:67 | D-026 |
| FW01 (relay) ↔ DC01 | | DHCP UDP 67; DC01's replies to the relay address in USERS | D-022 |
| USERS clients | DC01 | DNS 53, Kerberos 88, LDAP 389, SMB 445, RPC 135 and the dynamic RPC range, NTP 123 | Phase 09 |
| WKS-001 only | SERVERS | WinRM TCP 5985 — already enforced on the hosts by GPO | D-030, D-035 |
| SERVERS (and MGMT for monitoring) | USERS workstations | ICMP echo — allowed by the workstation firewall from 10.20.0.0/16 | D-036 |
| DC01 only | internet | NTP UDP 123 | D-014 |
| DC01 | FW01 | DNS to Unbound | D-011 |
| DC01 | broadcast / FW01 | NetBIOS UDP 137 and 138 — to be assessed | Phase 04, Phase 06 |
| Any lab host | USERS workstations | TCP 135 and TCP/UDP 7680 — currently open through local Windows rules; to be closed on the hosts and at OPNsense | D-036 update |
| USERS clients | FS01 | SMB TCP 445 — only to FS01; the SMB rules on FS01 are reported to accept any source, so the network rule is the limit | Phase 11, Phase 12 |
| MGMT (monitoring, repository 2) | Servers | ICMP echo — servers drop it by default; a host rule limited to the monitoring source is needed | Phase 11 |

## Known gaps

- The web GUI currently listens on all interfaces. Restricting it to MGMT is part of the firewall policy in Phase 13.
- USERS, SERVERS and MGMT have permissive allow rules during the build (D-007).
- Built-in local rules open TCP 135 (Remote Assistance DCOM-In) and TCP/UDP 7680 (Delivery Optimization) on workstations to the whole lab (D-036 update; Phase 13/14).
- `adm-` accounts and the built-in Administrator are outside `OU=Users`, so the screen lock does not apply to them (D-037; Phase 14).
- `ms-DS-MachineAccountQuota` is at its default of 10 (D-029; Phase 14).
- FS01's local Administrator password is the one set at installation and is the only known local credential until Windows LAPS in Phase 14.
- SMB on FS01 is not limited by source at host level (as reported in Phase 12) until the OPNsense policy in Phase 13.
- The execution policy on WKS-001 is the Windows 11 default (Restricted); scripts run with a process-only Bypass until the policy is set in Phase 14 (D-048).
- A user in two department groups would match two `T:` mappings; not tested (D-047).
- An explicit `BUILTIN\Administrators:(F)` entry on the share folders, not added by the script, is still to be explained (Phase 12 open issue).
- Data on `D:\Shares` has no Shadow Copies or backup until Phase 16.
