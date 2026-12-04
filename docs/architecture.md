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
| Management | Web GUI and SSH listen on MGMT only (10.20.40.254); SSH as root with an ED25519 key and passphrase, password login off (D-054) |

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

### Firewall policy

Explicit rules per interface, built on aliases (D-049) and introduced in Phase 13 by the cutover procedure of D-056. Rules are evaluated top-down, first match wins. Each interface ends with a logged block rule (D-050); pass rules are not logged, except DHCP on USERS.

| Alias | Type | Content |
|---|---|---|
| `H_DC01` | Host | 10.20.20.10 |
| `H_FS01` | Host | 10.20.20.20 |
| `H_WKS001` | Host | 10.20.10.100 (DHCP reservation) |
| `N_LAB` | Network | 10.20.0.0/16 |
| `P_AD_TCP` | Ports | 53, 88, 135, 389, 445, 464, 636, 3268, 3269 |
| `P_AD_UDP` | Ports | 53, 88, 123, 389, 464 |
| `P_RPC_DYN` | Ports | 49152–65535 |
| `P_WEB` | Ports | 80, 443 |
| `P_ADMIN` | Ports | 5985, 5986 (WinRM), 9389 (ADWS) |

**USERS**

| # | Action | Protocol | Source | Destination | Port | Purpose |
|---|---|---|---|---|---|---|
| 1 | Pass, logged | UDP | any, port 68 | any | 67 | DHCP requests and renewals (D-026) |
| 2 | Pass | TCP | USERS net | `H_DC01` | `P_AD_TCP` | DNS, Kerberos, RPC endpoint mapper, LDAP, SMB (SYSVOL), kpasswd, LDAPS, global catalogue |
| 3 | Pass | UDP | USERS net | `H_DC01` | `P_AD_UDP` | DNS, Kerberos, NTP, CLDAP, kpasswd |
| 4 | Pass | TCP | USERS net | `H_DC01` | `P_RPC_DYN` | Dynamic RPC (Netlogon, DCOM, RSAT) |
| 5 | Pass | TCP | USERS net | `H_FS01` | 445 | File shares (Phase 12) |
| 6 | Pass | TCP | `H_WKS001` | SERVERS net | `P_ADMIN` | WinRM and ADWS from the administration workstation only (D-051) |
| 7 | Pass | ICMP | USERS net | `N_LAB` | — | Diagnostics inside the lab (D-057) |
| 8 | Pass | TCP | USERS net | not `N_LAB` | `P_WEB` | Internet over HTTP/HTTPS only (D-052) |
| 9 | Block, logged | any | any | any | any | `BLOCK: USERS default deny` |

**SERVERS**

| # | Action | Protocol | Source | Destination | Port | Purpose |
|---|---|---|---|---|---|---|
| 1 | Pass | TCP/UDP | `H_DC01` | SERVERS address (FW01) | 53 | DC01's forwarder to Unbound (D-011) |
| 2 | Pass | UDP | `H_DC01` | USERS address (FW01) | 67 | DHCP replies to the relay (D-022) |
| 3 | Pass | UDP | `H_DC01` | not `N_LAB` | 123 | NTP for the PDC (D-014, D-053) |
| 4 | Pass | TCP | SERVERS net | not `N_LAB` | `P_WEB` | Windows Update, Defender |
| 5 | Pass | ICMP | SERVERS net | `N_LAB` | — | Diagnostics inside the lab |
| 6 | Block, logged | any | any | any | any | `BLOCK: SERVERS default deny` |

**MGMT:** only the automatic rules — anti-lockout to FW01 on TCP 22, 80 (redirect) and 443, `sshlockout`, `virusprot` — and `BLOCK: MGMT default deny`. The host reaches FW01 and nothing else (D-055).

**BACKUP:** no rules; everything is blocked until BK01 in Phase 16.

**WAN:** no rules; default block. Outbound internet access uses automatic Source NAT: all lab networks are translated to the WAN interface address.

Traffic between hosts in the same segment (for example workstation to workstation in USERS) does not pass FW01 and is controlled only by the host firewalls.

## DC01 — domain controller

| Property | Value |
|---|---|
| Hostname | `DC01.ad.paknaoo.test` |
| OS | Windows Server 2025 Standard Evaluation, Server Core |
| Resources | 2 GB RAM, 2 vCPU, 60 GB thin NVMe disk, UEFI with Secure Boot |
| Network | e1000e (Intel 82574L) on `winops-servers`, MAC 00:50:56:23:6A:A6 |
| IPv4 | 10.20.20.10/24, gateway 10.20.20.254 |
| Roles | AD DS, DNS Server (Phase 05), DHCP Server (Phase 08; service start delayed, D-058) |
| DNS client | 10.20.20.10, then 127.0.0.1 (D-013) |
| Management | Remote management enabled; remote desktop disabled; NetBIOS over TCP/IP disabled on the adapter (D-066) |
| Time | PDC emulator, syncs from `0/1/2.pool.ntp.org` (D-014); VMware time synchronisation fully disabled (D-009, D-015) |

The e1000e adapter was chosen because Windows Setup includes its driver; vmxnet3 would need the VMware Tools driver during installation.

IPv6 remains enabled in Windows on DC01, as Microsoft does not support disabling it on domain controllers. The lab is IPv4-only at the network level (D-004).

**Recovery:** DC01 is not restored from VMware snapshots. A snapshot restore rolls the AD database back in time: every change since the snapshot is lost, including computer account password changes, which breaks the secure channel of domain members; with more than one DC it also causes USN rollback. The temporary snapshot allowed by D-016 was deleted before the first domain join in Phase 09. DC01 is protected by System State backup from Phase 17; until then it has no backup at all, including of the schema extended in Phase 14.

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
| Management | Remote management only from WKS-001 (D-035); remote desktop disabled; NetBIOS over TCP/IP disabled on the adapter (D-066) |
| Local administrator | Built-in Administrator, password managed by Windows LAPS; decryptable by `GG_IT_SYSADMINS` (D-063) |
| Time | From DC01 through the domain hierarchy; VMware time synchronisation disabled |
| GPOs | GPO-SRV-WinRM-Restriction, GPO-SRV-LAPS, GPO-CMP-Inactivity-Lock, Default Domain Policy, GPO-Audit-Policy |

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

No other explicit entries: the `CREATOR OWNER`-derived Administrators entry was removed in Phase 14 (D-068).

Firewall: the built-in rules *File and Printer Sharing (Restrictive) (SMB-In)* (Domain profile) and *File Server Remote Management (SMB-In)* (any profile) allow TCP 445. OPNsense passes SMB only from USERS to FS01 (USERS rule 5).

## WKS-001 — administration workstation

| Property | Value |
|---|---|
| Hostname | `WKS-001.ad.paknaoo.test`, in `OU=Workstations` |
| OS | Windows 11 Enterprise Evaluation |
| Resources | 4 GB RAM, 2 vCPU, 64 GB thin NVMe disk, UEFI with Secure Boot, vTPM with partial encryption (D-027) |
| Network | Intel 82574L on `winops-users`, MAC 00:50:56:3A:15:9C; DHCP reservation 10.20.10.100 |
| Local administrator | `wksadmin` (D-028); password managed by Windows LAPS, decryptable by `GG_IT_HELPDESK` (D-063) |
| Time | From DC01 through the domain hierarchy; VMware time synchronisation disabled |
| Tools | RSAT: AD DS, DNS, DHCP, Group Policy; PowerShell Remoting to the servers |
| Role | Administration workstation and the single evidence collection point (D-030); the only source allowed to use WinRM on servers (D-035) |
| Firewall | GPO-WKS-Firewall, configured only in Advanced Security (D-039): all profiles on, inbound Block, drop logging, ICMP from 10.20.0.0/16 (D-036); inbound TCP 135 and TCP/UDP 7680 blocked (D-067) |
| Scripts | Execution policy RemoteSigned by GPO (D-065) |
| NetBIOS | Disabled through DHCP (D-066) |

## WKS-002 — staff workstation

| Property | Value |
|---|---|
| Hostname | `WKS-002.ad.paknaoo.test`, in `OU=Workstations`; joined by the help desk (D-061, D-071), owner `adm-ewan.campbell` |
| OS | Windows 11 Enterprise Evaluation |
| Resources | 4 GB RAM, 2 vCPU, 64 GB thin NVMe disk, UEFI with Secure Boot, vTPM with partial encryption (D-027) |
| Network | Intel 82574L on `winops-users`, static MAC 00:50:56:3A:16:02 (D-069); DHCP reservation 10.20.10.101 |
| Local administrator | `wksadmin`; password managed by Windows LAPS, decryptable by `GG_IT_HELPDESK` (D-063) |
| Time | From DC01 through the domain hierarchy; VMware time synchronisation disabled in the `.vmx` |
| Role | A staff workstation: no RSAT, not a WinRM source (`P_ADMIN` only from `H_WKS001`, D-051) |
| Configuration | Group Policy only: the same six GPOs as WKS-001; nothing configured locally apart from `wksadmin` |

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
| Built-in Administrator | `PAKNAOO\Administrator`, kept as a break-glass account and still used for configuration work; also the only member of Schema Admins |
| Schema | Extended for Windows LAPS on 2026-12-01 (D-062) |
| Machine account quota | 0 — computer accounts are created by delegated roles (D-061) |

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
| `GG_IT_HELPDESK` | Global, security | Help desk role: `adm-ewan.campbell`, `adm-nadia.kowalski`, `GG_IT_SYSADMINS` (D-059) |
| `GG_IT_SYSADMINS` | Global, security | Systems administration role: `adm-sophie.clarke`, `adm-jamie.robertson` (D-059) |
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

### Delegated administration

Rights are granted to the role groups by [`scripts/14-Set-ADDelegation.ps1`](../scripts/14-Set-ADDelegation.ps1) and the Windows LAPS cmdlets. No `adm-` account is a member of a built-in privileged group; Account Operators is empty.

| Role | Where | Rights |
|---|---|---|
| Help desk (`GG_IT_HELPDESK`) | User objects in `OU=Users` | Reset password; read/write `lockoutTime` (unlock) and `pwdLastSet` (must change at next logon) (D-060) |
| Help desk | The six department `GG_*` groups | Read/write `member` (D-060) |
| Help desk | `OU=Workstations` | Create and delete computers; on computers: reset password, account restrictions, validated writes to DNS host name and SPN (D-061) |
| Help desk | `OU=Workstations` | Read and reset the Windows LAPS password; decryptor in `GPO-WKS-LAPS` (D-063) |
| Systems administration (`GG_IT_SYSADMINS`) | Everything the help desk has, by nesting | — |
| Systems administration | `OU=Servers` | Computer accounts as above; read and reset the Windows LAPS password; decryptor in `GPO-SRV-LAPS` |
| `OWNER RIGHTS` | Computer objects in `OU=Workstations` and `OU=Servers` | Read Control only, so the creator of a computer object cannot change its permissions (D-070) |

Not delegated: `OU=Admin Accounts`, the built-in Administrator, the `GG_IT_*` and `DL_FS_*` groups, and any other user attribute. Every delegated action is recorded on DC01 under the `adm-` account (events 4724, 4728/4729, 4741/4743, 4767).

### Account lifecycle

- **Joiner:** account in the department OU, member of `GG_<department>` and `DG_ALL_STAFF`, must change password at first logon.
- **Admin:** separate `adm-` account in Admin Accounts, no standing privileged group membership (D-019); rights through a role group (D-059). The help desk cannot reset or unlock `adm-` accounts; that is escalated (INC001).
- **Mover:** the help desk changes the department group. Mappings and `whoami /groups` can need a second logon (D-073); access through an open SMB session lasts until it is closed, so an urgent removal follows D-072 (INC007).
- **Joining a workstation:** rename locally, then join with a help desk `adm-` account from an elevated window (D-071).
- **Leaver:** account disabled, moved to Disabled Objects and removed from all groups, but not deleted, so its SID and history remain available for audit. `peter.dunn` is created by the Phase 07 script directly in this end state.

## Group Policy

GPOs are created and linked with PowerShell; settings the GroupPolicy module cannot write are edited in GPMC (D-031). ADMX templates come from the Central Store in SYSVOL. The full configuration is in the [Phase 10 GPO report](../evidence/phase-10-gpo/reports/phase10_gpo_all.html).

| GPO | Linked to | Purpose |
|---|---|---|
| Default Domain Policy | Domain root | Password and lockout policy (D-032) |
| GPO-Audit-Policy | Domain root | Advanced audit, process command lines, Script Block Logging, 256 MB Security log (D-033) |
| Default Domain Controllers Policy | Domain Controllers | Unchanged |
| GPO-SRV-WinRM-Restriction | Servers (FS01), Domain Controllers | WinRM (TCP 5985/5986) blocked from every address except WKS-001 (D-035) |
| GPO-SRV-LAPS | Servers | Windows LAPS for the built-in Administrator; backup to AD, encrypted, decryptor `GG_IT_SYSADMINS` (D-063) |
| GPO-CMP-Inactivity-Lock | Workstations, Servers, Domain Controllers | Machine inactivity limit 900 s for every account (D-064) |
| GPO-WKS-Security-Baseline | Workstations | Ten hardening settings and Windows Update (D-034); execution policy RemoteSigned (D-065); Delivery Optimization HTTP-only (D-067) |
| GPO-WKS-Firewall | Workstations | Firewall profiles, drop logging, lab ICMP — Advanced Security only (D-036, D-039); inbound Block for TCP 135 and TCP/UDP 7680 (D-067) |
| GPO-WKS-LAPS | Workstations | Windows LAPS for `wksadmin`; backup to AD, encrypted, decryptor `GG_IT_HELPDESK` (D-063) |
| GPO-USR-Screen-Lock | Users | Password-protected screen saver after 600 s, not changeable (D-037); the machine limit of D-064 covers accounts outside `OU=Users` |
| GPO-USR-Drive-Mappings | Users | `P:` → `\\FS01\Company` for all; `T:` → own department folder, item-level targeting on `GG_*`, action Update (D-047); a user in two departments gets one `T:` (D-047 update) |

### Password and lockout policy

| Setting | Value |
|---|---|
| Minimum length | 14 characters, complexity on |
| Maximum age | None — no periodic expiry (NCSC guidance) |
| Minimum age / history | 1 day / 24 passwords |
| Lockout | 5 failed attempts → locked for 15 minutes; counter resets after 15 minutes; built-in Administrator included |

### Windows LAPS

| Setting | Workstations | Servers |
|---|---|---|
| Managed account | `wksadmin` | Built-in Administrator |
| Backup | Active Directory, encrypted | Active Directory, encrypted |
| Decryptor | `GG_IT_HELPDESK` (SID) | `GG_IT_SYSADMINS` (SID) |
| Length / complexity | 20 / upper, lower, digits, specials | same |
| Age / encrypted history | 30 days / 6 | same |
| After use | Windows default: reset and log off after 24 hours | same |

Domain controllers have no LAPS policy, so the DSRM password is not managed. Passwords are never displayed in evidence: validation uses metadata only, without `-AsPlainText`.

### Remote management access

| Layer | Control | State |
|---|---|---|
| Host firewall on servers and DC | GPO-SRV-WinRM-Restriction: Block 5985/5986 except from 10.20.10.100 | In place (Phase 10) |
| Network | OPNsense: WinRM and ADWS (`P_ADMIN`) to SERVERS only from `H_WKS001` (D-051) | In place (Phase 13) |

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
| Server | DC01 (10.20.20.10), authorised in AD; service *Automatic (Delayed Start)*, available about 2.5 minutes after DC01 starts (D-058) |
| Relay | FW01, interface USERS → 10.20.20.10, agent information off (D-022) |
| Scope | USERS 10.20.10.0/24, range .100–.199, lease 8 days (D-024) |
| Options | 3 Router 10.20.10.254 · 6 DNS 10.20.20.10 (D-025) · 15 Domain `ad.paknaoo.test` · vendor class *Microsoft Windows 2000 Options*: 001 Disable NetBIOS = 2 (D-066) |
| DNS registration | As `PAKNAOO\svc-dhcp-dns`; zones accept secure updates only (D-023) |

Reservations: 10.20.10.100 for WKS-001 (MAC 00-50-56-3a-15-9c), because the WinRM restriction depends on that address (D-035); 10.20.10.101 for WKS-002 (MAC 00-50-56-3a-16-02). Every VM has a static MAC, so reservations survive a move or copy of the VM (D-069).

USERS address plan: .1–.99 static and reservations, .100–.199 DHCP, .254 gateway. SERVERS, BACKUP and MGMT use static addresses.

## Service accounts

| Account | OU | Used for | Groups | Notes |
|---|---|---|---|---|
| `svc-dhcp-dns` | Service Accounts | DHCP dynamic DNS updates (D-023) | None | Password never expires, cannot be changed by the user; rotated manually together with the DHCP credential |

## Time

Hierarchy: `pool.ntp.org` (three peers) → DC01, PDC emulator, reliable time source → domain members (`NT5DS`). See D-014.

VMware does not set the time of DC01 at all (D-015).

## Lab operation

- Start order: FW01 → DC01 → other servers → workstations. Start workstations only when DC01 is fully up; DHCP answers about 2.5 minutes after DC01 starts (D-058, INC012).
- At the start of each session: `w32tm /resync` on DC01.
- Shut down cleanly; never suspend a VM. Remote shutdown of a server: `Invoke-Command -ComputerName <server> { Stop-Computer -Force }` (LL-071).

## Firewall log: expected entries

Blocked traffic that is logged but needs no rule (Phase 13 validation):

| Traffic | Logged as | Why it is expected |
|---|---|---|
| NetBIOS UDP 137/138 broadcasts to `.255` | `BLOCK: USERS/SERVERS default deny` | Until Phase 14 only; gone since NetBIOS over TCP/IP was disabled (D-066). A new entry points at a host without the setting |
| QUIC, UDP 443 to the internet | `BLOCK: USERS default deny` | Not allowed (D-052); clients fall back to TCP 443 |
| Single TCP packets with flags `RA`, `A`, `PA` or `FA` | `BLOCK: <IF> default deny` | Late packets after a state closed; only a blocked `S` points at a missing rule (LL-060) |

## Known gaps

- FW01 is administered as root (by key only); a named administrator account with `sudo` is the production practice (D-054).
- BACKUP has no firewall rules until BK01 is built in Phase 16.
- Monitoring from MGMT (repository 2) has no rules yet; MGMT is blocked from every lab segment (D-055).
- The OPNsense configuration after Phase 13 is to be exported to the host, outside the repository, in Phase 17.
- DC01 has no backup until Phase 17; the schema has been extended for Windows LAPS since the last possible restore point.
- The built-in Administrator is still used for configuration work, including local administration on WKS-002, and is the only member of Schema Admins. Best practice keeps Schema Admins empty except during a schema change.
- The DSRM password on DC01 is not managed by Windows LAPS (D-062).
- A Domain Admin can grant itself LAPS decryption; this is logged, but it is accountability, not a boundary (D-063).
- The help desk can add any user, including its members' own standard accounts, to a department group; mitigated by audit (D-060).
- DHCP is unavailable for about 2.5 minutes after DC01 starts (D-058).
- No Remote Assistance and no inbound RPC management on workstations (D-067). The TCP 135 block is proven workstation to workstation; TCP/UDP 7680 only by policy state, because nothing listens on it.
- SMB on FS01 is not limited by source at host level; the limit is the OPNsense USERS rule (Phase 12, Phase 13).
- A user in two department groups gets only one `T:` (D-047 update).
- Changes to share permissions are not audited: the `File Share` audit subcategory is off (INC005, Phase 18).
- With fast logon optimisation, group changes reach the local token and drive mappings one logon late; an open SMB session keeps its access until it is closed (D-072, D-073).
- Clipboard from the host to WKS-002 does not work in a standard user's session (LL-087).
- Data on `D:\Shares` has no Shadow Copies or backup until Phase 16.
