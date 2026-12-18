# Architecture

> Living document — extended as each phase is built and validated.

## Virtual networks

All lab segments are host-only VMnets in VMware Workstation Pro 25H2, named with a `winops-` prefix to separate them from other labs on the same host (D-002). OPNsense (FW01) routes between them and provides the default gateway `.254` in each segment.

| Segment | VMnet | Name | Subnet | Gateway | Host adapter | VMware DHCP | Purpose |
|---|---|---|---|---|---|---|---|
| WAN | VMnet8 | (VMware NAT) | 192.168.126.0/24 | 192.168.126.2 (VMware NAT) | Yes | Enabled | Internet access for FW01 |
| USERS | VMnet12 | `winops-users` | 10.20.10.0/24 | 10.20.10.254 | No | Disabled | Workstations |
| SERVERS | VMnet13 | `winops-servers` | 10.20.20.0/24 | 10.20.20.254 | No | Disabled | DC01, FS01 |
| BACKUP | VMnet14 | `winops-backup` | 10.20.30.0/24 | 10.20.30.254 | No | Disabled | BK01; backup traffic from FS01 and DC01 only |
| MGMT | VMnet15 | `winops-mgmt` | 10.20.40.0/24 | 10.20.40.254 | Yes — host 10.20.40.1 | Disabled | Host management access to FW01 only (D-001, D-055) |

Only MGMT has a host virtual adapter, so the host cannot bypass the firewall to reach USERS, SERVERS or BACKUP (D-001).

## FW01 — OPNsense

| Property | Value |
|---|---|
| Hostname | `FW01.ad.paknaoo.test` |
| Version | OPNsense 26.7.10p2 (updated from 26.7.7 on 2026-12-06; configuration exports before and after kept on the host, outside the repository) |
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

Explicit rules per interface, built on aliases (D-049) and introduced in Phase 13 by the cutover procedure of D-056. Rules are evaluated top-down, first match wins. Each interface ends with a logged block rule (D-050); pass rules are not logged, except DHCP on USERS and the two SMB rules to BK01 (D-091).

| Alias | Type | Content |
|---|---|---|
| `H_DC01` | Host | 10.20.20.10 |
| `H_FS01` | Host | 10.20.20.20 |
| `H_WKS001` | Host | 10.20.10.100 (DHCP reservation) |
| `H_BK01` | Host | 10.20.30.10 (Phase 16) |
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
| 7 | Pass | TCP | `H_WKS001` | `H_BK01` | `P_ADMIN` | WinRM and ADWS to BK01 from the administration workstation only (D-051, D-074) |
| 8 | Pass | ICMP | USERS net | `N_LAB` | — | Diagnostics inside the lab (D-057) |
| 9 | Pass | TCP | USERS net | not `N_LAB` | `P_WEB` | Internet over HTTP/HTTPS only (D-052) |
| 10 | Block, logged | any | any | any | any | `BLOCK: USERS default deny` |

**SERVERS**

| # | Action | Protocol | Source | Destination | Port | Purpose |
|---|---|---|---|---|---|---|
| 1 | Pass | TCP/UDP | `H_DC01` | SERVERS address (FW01) | 53 | DC01's forwarder to Unbound (D-011) |
| 2 | Pass | UDP | `H_DC01` | USERS address (FW01) | 67 | DHCP replies to the relay (D-022) |
| 3 | Pass | UDP | `H_DC01` | not `N_LAB` | 123 | NTP for the PDC (D-014, D-053) |
| 4 | Pass | TCP | SERVERS net | not `N_LAB` | `P_WEB` | Windows Update, Defender |
| 5 | Pass | ICMP | SERVERS net | `N_LAB` | — | Diagnostics inside the lab |
| 6 | Pass, logged | TCP | `H_FS01` | `H_BK01` | 445 | Backup data and the status marker (D-074); logged since Phase 18 (D-091) |
| 7 | Pass, logged | TCP | `H_DC01` | `H_BK01` | 445 | DC01 System State, GPO and DHCP copies (D-082) |
| 8 | Block, logged | any | any | any | any | `BLOCK: SERVERS default deny` |

**MGMT:** only the automatic rules — anti-lockout to FW01 on TCP 22, 80 (redirect) and 443, `sshlockout`, `virusprot` — and `BLOCK: MGMT default deny`. The host reaches FW01 and nothing else (D-055).

**BACKUP** (Phase 16, D-074)

| # | Action | Protocol | Source | Destination | Port | Purpose |
|---|---|---|---|---|---|---|
| 1 | Pass | TCP | `H_BK01` | `H_DC01` | `P_AD_TCP` | AD services |
| 2 | Pass | UDP | `H_BK01` | `H_DC01` | `P_AD_UDP` | DNS, Kerberos, NTP |
| 3 | Pass | TCP | `H_BK01` | `H_DC01` | `P_RPC_DYN` | Dynamic RPC |
| 4 | Pass | ICMP | BACKUP net | `N_LAB` | — | Diagnostics inside the lab (D-057) |
| 5 | Pass | TCP | `H_BK01` | not `N_LAB` | `P_WEB` | Internet over HTTP/HTTPS only (D-052) |
| 6 | Block, logged | any | any | any | any | `BLOCK: BACKUP default deny` |

BK01 starts no connection to FS01 or to USERS; FS01 and DC01 reach BK01 through SERVERS rules 6 and 7, WKS-001 through USERS rule 7.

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
| Backup | Windows Server Backup feature (Phase 17); task `\paknaoo\DC01-Backup` as SYSTEM, daily 21:30 (D-084); see [Backup](#backup) |
| Scripts and local backups | `C:\Scripts` and `C:\Backup`: SYSTEM and Administrators only, nothing inherited |

The e1000e adapter was chosen because Windows Setup includes its driver; vmxnet3 would need the VMware Tools driver during installation.

IPv6 remains enabled in Windows on DC01, as Microsoft does not support disabling it on domain controllers. The lab is IPv4-only at the network level (D-004).

**Recovery:** DC01 is not restored from VMware snapshots. A snapshot restore rolls the AD database back in time: every change since the snapshot is lost, including computer account password changes, which breaks the secure channel of domain members; with more than one DC it also causes USN rollback. The temporary snapshot allowed by D-016 was deleted before the first domain join in Phase 09. Since Phase 17 DC01 has a System State backup on BK01 (D-082, D-084). With a single DC, a restore in Directory Services Restore Mode rolls the whole directory back to the backup; it has not been tested, because DC01 is not restored in this lab. A deleted AD object is restored from the AD Recycle Bin instead, enabled in Phase 18 (D-090).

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
| Local Administrators group | `FS01\Administrator`, Domain Admins and, since Phase 19, `GG_IT_SYSADMINS` through Restricted Groups (D-093) |
| Time | From DC01 through the domain hierarchy; VMware time synchronisation disabled |
| GPOs | GPO-SRV-WinRM-Restriction, GPO-SRV-LAPS, GPO-CMP-Inactivity-Lock, GPO-SRV-FS01-Audit-FileShare, GPO-SRV-Sysadmins-LocalAdmin, Default Domain Policy, GPO-Audit-Policy, GPO-CMP-SvcBackup-Deny-Logon |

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

Backup (Phase 16): Shadow Copies on `D:` (D-078), Windows Server Backup of `D:` to `\\BK01\Backup$` (D-079), `svc-backup` in the local Backup Operators group (D-080), status marker task (D-077). See [Backup](#backup).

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
| Power | Sleep on AC disabled locally (D-092); screen off after 5 minutes; the 15-minute machine inactivity lock of D-064 applies |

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

## BK01 — backup server

| Property | Value |
|---|---|
| Hostname | `BK01.ad.paknaoo.test`, in `OU=Tier0Servers` since Phase 18 (D-089); joined into `OU=Servers` with `Add-Computer -OUPath` by `adm-sophie.clarke` (D-041 update); owner Domain Admins since Phase 18 |
| OS | Windows Server 2025, Server Core |
| Resources | 2 GB RAM (about 12 GB during installation, LL-092), 2 vCPU; NVMe disks: 60 GB system, 80 GB backup |
| Backup volume | `E:`, GPT, NTFS, label *Backup* |
| Roles | File Server role service (`FS-FileServer`) |
| Network | e1000e on `winops-backup`, static MAC 00:50:56:2B:C7:62 (D-069) |
| IPv4 | 10.20.30.10/24, static |
| Management | WinRM only from WKS-001 (USERS rule 7, GPO-SRV-WinRM-Restriction); NetBIOS over TCP/IP disabled on the adapter (D-066) |
| Local administrator | Built-in Administrator, password managed by Windows LAPS (`GPO-T0-LAPS`); decryptable only by `GG_T0_ADMINS`, kept empty (D-089) |
| Time | From DC01 through the domain hierarchy; set by hand before the join (D-075); VMware time synchronisation disabled in the `.vmx` |
| GPOs | GPO-SRV-WinRM-Restriction, GPO-CMP-Inactivity-Lock, GPO-T0-LAPS, Default Domain Policy, GPO-Audit-Policy, GPO-CMP-SvcBackup-Deny-Logon |

| Share | Path | Share permissions | NTFS | Encryption |
|---|---|---|---|---|
| `Backup$` | `E:\Backup` | Administrators Full, `svc-backup` Change | SYSTEM F, Administrators F, `svc-backup` M; nothing inherited | `EncryptData` (D-076) |
| `Status$` | `E:\Status` | Administrators Full, `FS01$` Change | SYSTEM F, Administrators F, `FS01$` M; nothing inherited | `EncryptData` (D-076) |
| `DCBackup$` | `E:\DCBackup` | Administrators Full, `DC01$` Change | SYSTEM F, Administrators F, `DC01$` M; nothing inherited | `EncryptData` (D-082) |

`Backup$` and `Status$` are built and checked by [`scripts/16-New-BackupInfrastructure.ps1`](../scripts/16-New-BackupInfrastructure.ps1), together with the FS01 side of the backup. `DCBackup$` was created by hand in Phase 17 and is not yet in a script.

**Tier 0:** `DCBackup$` holds DC01's System State, including the AD database (D-082), so BK01 is administered as Tier 0 (D-089): it sits in its own OU with no delegation to the `GG_IT_*` roles, its local administrators are the built-in Administrator and Domain Admins, and its LAPS password can be decrypted only by `GG_T0_ADMINS`, which is kept empty. Break-glass read: add an account to `GG_T0_ADMINS`, `klist purge`, read, remove the account, `Reset-LapsPassword` on BK01. Known limitation: a station that has decrypted once kept decrypting without the membership (LL-110).

## Backup

| Layer | What | Where | When | Restores |
|---|---|---|---|---|
| 1 — Shadow Copies | `D:` on FS01, shadow storage on `D:`, max 4 GB (D-078) | FS01 | Daily 19:00 and 20:00 | A deleted or overwritten file or folder, by the user or help desk through Previous Versions |
| 2 — Windows Server Backup | `D:` on FS01, VSS copy backup (D-079) | `\\BK01\Backup$`, one copy only (D-081) | Daily 21:00, as `svc-backup` (D-080) | Anything on `D:`, including loss of the volume (INC009) |
| Status marker | JSON with the last successful backup, written as `FS01$` (D-077) | `\\BK01\Status$\FS01_backup_status.json` | 30 s after each successful backup (event 4) | — (a health signal, checked by its timestamp; no monitoring tool reads it) |
| DC01 System State | AD database, SYSVOL, registry, as `DC01$` (D-082) | `\\BK01\DCBackup$\WindowsImageBackup`, one copy only | Within the 21:30 task when the last success is 7 days old (D-084) | The whole directory, in DSRM — not tested |
| DC01 configuration | `Backup-GPO -All` and `Export-DhcpServer -Leases` (D-084) | `C:\Backup` on DC01 and `\\BK01\DCBackup$\Config`, 7 versions each | Daily 21:30, as SYSTEM | One GPO (`Import-GPO`, tested); DHCP (`Import-DhcpServer`, not tested) |
| FW01 configuration | Encrypted XML export, by hand after changes | The host, outside the repository | After changes | Full restore with reboot, tested (Phase 17) |

Not backed up: FS01's system volume (FS01 is rebuilt, D-079); BK01 itself, which holds the only off-host copies.

Restore from layer 2 in a remote session: give the target explicitly, `Get-WBBackupSet -BackupTarget (New-WBBackupTarget -NetworkPath '\\BK01\Backup$' -Credential <svc-backup>)`, then `Start-WBFileRecovery -Recursive` to the original location (LL-102, INC009). Restore from layer 1 by command line: open Previous Versions first (LL-099).

The scheduled backup cannot be started on demand; to test it, add a schedule time a few minutes ahead and set it back afterwards (LL-095).

The FS01 backup task catches up after a missed 21:00, a few minutes after FS01 starts; BK01 must be running by then (D-083, LL-103). The DC01 task also has `StartWhenAvailable`; DC01 starts before BK01, and after a missed 21:30 the task started 3–8 minutes after DC01, twice only about 20 s after BK01 had started. The copy succeeded every time; a retry of the copy is identified but not implemented (D-084 update).

### Recovery objectives

The lab has no business targets, so this records what it **achieves**, marked as measured, estimated or untested. The lab runs only in evening sessions, so every RPO applies only while it is running.

| Asset | Layer | RPO | RTO | Status |
|---|---|---|---|---|
| FS01 files | Shadow Copies on `D:` (19:00, 20:00) | Last snapshot | Minutes, user self-service (Previous Versions) | Works (Phase 16); restore time not measured |
| FS01 files | Windows Server Backup to BK01 (21:00, catch-up at start, D-083) | Last 21:00 run, or the start of the next session if 21:00 was missed | Single folder: minutes; the recovery operation itself about 1 s (INC009) | Measured |
| Whole FS01 | Rebuild (installation, join, scripts 12 and 16) and restore of `D:` | As above | Not measured | Estimate only |
| AD (DC01) | System State, every 7 days (D-084) | Up to 7 days plus the time to the next session | Restore in DSRM | **Untested** — DC01 is not restored in this lab; content checked in the catalogue (`Application = AD`, LL-117) |
| Deleted AD objects | AD Recycle Bin (D-090), objects deleted since 2026-12-12 | The moment of deletion; kept 180 days | Minutes, `Restore-ADObject`, with group membership | Restore tested (Phase 18) |
| GPOs | `Backup-GPO`, daily, 7 versions | Up to one lab day | Minutes per GPO | Restore tested (`Import-GPO`) |
| DHCP | Export daily, 7 versions; built-in database backup every 60 minutes on DC01 | One lab day (60 minutes locally) | `Import-DhcpServer` | Import untested |
| FW01 | Encrypted export, by hand after changes | Last export | About 1 minute from the click; 22 s without traffic (restore on a running FW01) | Measured; a full rebuild after losing the VM is not measured |

Limitations:

1. Every layer has a history on the same machine that does not survive losing that machine: Shadow Copies on FS01, the 60-minute DHCP backup on DC01, the configuration history on FW01. Each needs its off-host copy.
2. The off-host copies keep **one version** for Windows Server Backup and System State on a network share (D-081, confirmed for DC01 on 2026-12-10). History exists only for Shadow Copies, GPOs (7) and DHCP (7).
3. One physical host and one SSD: no 3-2-1 — two copies, one medium, nothing off-site.
4. No immutable copy: `DC01$` and `svc-backup` have Modify on their shares and can delete their own backups. Malware running as SYSTEM on DC01 could delete the DC01 backups.
5. BK01 holds Tier 0 data (D-082); it is separated as a Tier 0 asset (D-089), with the limitation of LL-110.
6. One DC: in production a second DC is the first line of AD resilience; backups are for forest recovery, corruption or a bad change that has replicated.
7. The AD Recycle Bin is enabled since 2026-12-12 (D-090) and protects only objects deleted after that, for 180 days; anything older, or a corruption of the directory, needs System State. All OUs, including `OU=Domain Controllers` (D-085), are protected from accidental deletion; user objects are not protected by default.

## Evidence flow

```text
DC01, other servers ──WinRM (Copy-Item -FromSession)──▶ WKS-001  C:\Evidence
                                                          │
                                       VMware Shared Folder (WKS-001 only,
                                       enabled until next power off — check
                                       with Test-Path at session start, LL-098)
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
    │   ├── Servers
    │   └── Tier0Servers     BK01 (D-089)
    ├── Groups
    │   ├── Security
    │   └── Distribution
    ├── Service Accounts
    └── Disabled Objects     leavers
```

All 18 OUs are protected from accidental deletion (D-017, D-089), and so is the built-in `OU=Domain Controllers` since Phase 18 (D-085). The AD Recycle Bin is enabled (D-090). Changes to objects under `OU=PAKNAOO` are audited (D-086). The structure is created by [`scripts/07-New-ADStructure.ps1`](../scripts/07-New-ADStructure.ps1) (D-020).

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
| `GG_T0_ADMINS` | Global, security | **Kept empty**; LAPS decryptor for BK01; an account is added only for the duration of a break-glass read (D-089) |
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
| Systems administration | `OU=Servers` | Computer accounts as above; read and reset the Windows LAPS password; decryptor in `GPO-SRV-LAPS`; local administrator on the member servers through `GPO-SRV-Sysadmins-LocalAdmin`, so WinRM works with the named `adm-` account (D-093, INC010) |
| Tier 0 (`GG_T0_ADMINS`, kept empty) | `OU=Tier0Servers` | Read the Windows LAPS password; decryptor in `GPO-T0-LAPS`; no other delegation on the OU (D-089) |
| `OWNER RIGHTS` | Computer objects in `OU=Workstations`, `OU=Servers` and `OU=Tier0Servers` | Read Control only, so the creator of a computer object cannot change its permissions (D-070; confirmed on `OU=Servers` with BK01, D-070 update). The existing objects carry no creator entries; whether a delegated join adds them to a new object is open (D-070 update, Phase 18) |

Not delegated: `OU=Admin Accounts`, the built-in Administrator, the `GG_IT_*` and `DL_FS_*` groups, and any other user attribute. Every delegated action is recorded on DC01 under the `adm-` account (events 4724, 4728/4729, 4741/4743, 4767); since Phase 18 changes to objects under `OU=PAKNAOO` are also recorded as 5136, 5137, 5141 and 5138 (D-086).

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
| GPO-Audit-Policy | Domain root | Advanced audit (17 subcategories), process command lines, Script Block Logging, 256 MB Security log (D-033) |
| GPO-CMP-SvcBackup-Deny-Logon | Domain root | Deny local and RDP logon for `svc-backup`; batch and network logon untouched (D-088) |
| Default Domain Controllers Policy | Domain Controllers | Unchanged |
| GPO-SRV-WinRM-Restriction | Servers (FS01), Tier0Servers (BK01), Domain Controllers | WinRM (TCP 5985/5986) blocked from every address except WKS-001 (D-035) |
| GPO-SRV-LAPS | Servers | Windows LAPS for the built-in Administrator; backup to AD, encrypted, decryptor `GG_IT_SYSADMINS` (D-063) |
| GPO-SRV-FS01-Audit-FileShare | Servers, applied to FS01 only (security filtering) | Advanced Audit *File Share*, Success and Failure (D-087) |
| GPO-SRV-Sysadmins-LocalAdmin | Servers | Restricted Groups, *Member of*: `GG_IT_SYSADMINS` in the local Administrators group; not in effect on Tier0Servers or Domain Controllers (D-093) |
| GPO-T0-LAPS | Tier0Servers | Windows LAPS as GPO-SRV-LAPS, decryptor `GG_T0_ADMINS` (D-089) |
| GPO-CMP-Inactivity-Lock | Workstations, Servers, Tier0Servers, Domain Controllers | Machine inactivity limit 900 s for every account (D-064) |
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

| Setting | Workstations | Servers | Tier 0 servers (BK01) |
|---|---|---|---|
| Managed account | `wksadmin` | Built-in Administrator | Built-in Administrator |
| Backup | Active Directory, encrypted | Active Directory, encrypted | Active Directory, encrypted |
| Decryptor | `GG_IT_HELPDESK` (SID) | `GG_IT_SYSADMINS` (SID) | `GG_T0_ADMINS` (SID), kept empty (D-089) |
| Length / complexity | 20 / upper, lower, digits, specials | same | same |
| Age / encrypted history | 30 days / 6 | same | same |
| After use | Windows default: reset and log off after 24 hours | same | same; reset by hand after a break-glass read |

Domain controllers have no LAPS policy, so the DSRM password is not managed. Passwords are never displayed in evidence: validation uses metadata only, without `-AsPlainText`.

### Remote management access

| Layer | Control | State |
|---|---|---|
| Host firewall on servers and DC | GPO-SRV-WinRM-Restriction: Block 5985/5986 except from 10.20.10.100 | In place (Phase 10) |
| Network | OPNsense: WinRM and ADWS (`P_ADMIN`) to SERVERS only from `H_WKS001` (D-051) | In place (Phase 13) |
| Authorisation | WinRM endpoint: local Administrators. Domain Admins everywhere; `GG_IT_SYSADMINS` on the member servers in `OU=Servers` only, not on BK01 or DC01 (D-093) | In place (Phase 19) |

### Audit coverage

| What | Where | Events | Since |
|---|---|---|---|
| Advanced audit, 17 subcategories: logon, account management, Kerberos, process creation with command line, policy changes, Directory Service Changes | All domain machines (GPO-Audit-Policy) | 4624/4625, account and group management (for example 4720, 4724, 4728, 4740), 4768/4769/4771, 4688 and others | Phase 10 (D-033) |
| Changes to directory objects | Objects under `OU=PAKNAOO` (SACL, D-086) | 5136, 5137, 5141, 5138 | Phase 18 |
| Share added, changed, deleted, accessed | FS01 only (D-087) | 5142, 5143, 5144, 5140 | Phase 18 |

Not audited: *Detailed File Share* (5145) and file system object access; directory objects outside `OU=PAKNAOO`, apart from the default audit entries. The Security log is 256 MB and circular on DC01, FS01 and BK01; on 2026-12-12 none had wrapped since the server was built. Directory change events arrive a few seconds after the matching account management events (LL-108).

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
| `svc-backup` | Service Accounts | Windows Server Backup of FS01 to `\\BK01\Backup$`; the backup task runs as this account (D-080) | No domain groups; local Backup Operators on FS01 only | Password never expires, cannot be changed by the user, held only in the password manager. Can read all FS01 data; local and RDP logon denied on every domain machine — the backup uses batch logon on FS01 and network logon on BK01 (D-088) |

## Time

Hierarchy: `pool.ntp.org` (three peers) → DC01, PDC emulator, reliable time source → domain members (`NT5DS`). See D-014.

VMware does not set the time of DC01 at all (D-015).

A Windows client 30 minutes ahead still logged on and reached its share: the client measured the skew and its requests succeeded, while DC01 logged 4769 with status `0x25` (INC011, LL-106). Who changed the time is recorded in the System log, Kernel-General ID 1.

## Lab operation

- Start order: FW01 → DC01 → BK01 → FS01 → workstations. BK01 before FS01, so that a missed backup catches up successfully (D-083). Start workstations only when DC01 is fully up; DHCP answers about 2.5 minutes after DC01 starts (D-058, INC012).
- At the start of each session: `w32tm /resync` on DC01.
- Shut down cleanly; never suspend a VM. Remote shutdown of a server: `Invoke-Command -ComputerName <server> { Stop-Computer -Force }` (LL-071).
- During updates, shut down the VMs that are not needed; the host ran out of memory once (LL-092).
- The FS01 backup runs at 21:00 and the DC01 task at 21:30; a missed run catches up after the next start (D-079, D-083, D-084).
- Evaluation licences, measured on 2026-12-06: DC01 to 2027-04-13 and FS01 to 2027-04-27, one rearm left each; WKS-001 to 2027-01-23, two rearms left, rearm planned for 9–16 January 2027. WKS-002, measured on 2026-12-10: to 2027-03-03, two rearms left. BK01 not yet measured.

## Firewall log: expected entries

Blocked traffic that is logged but needs no rule (Phase 13 validation):

| Traffic | Logged as | Why it is expected |
|---|---|---|
| NetBIOS UDP 137/138 broadcasts to `.255` | `BLOCK: <IF> default deny` | Until Phase 14 only; gone since NetBIOS over TCP/IP was disabled (D-066). A new entry points at a host without the setting — BK01 sent them until it was disabled there on 2026-12-06 |
| QUIC, UDP 443 to the internet | `BLOCK: USERS default deny` | Not allowed (D-052); clients fall back to TCP 443 |
| Single TCP packets with flags `RA`, `A`, `PA` or `FA` | `BLOCK: <IF> default deny` | Late packets after a state closed; only a blocked `S` points at a missing rule (LL-060) |

The Live View *contains* filter matches part of a value: port `137` also matches source port `58137` (LL-100).

## Known gaps

- FW01 is administered as root (by key only); a named administrator account with `sudo` is the production practice (D-054).
- There is no monitoring system: MGMT is blocked from every lab segment (D-055), and the backup status marker (D-077) is checked by hand.
- The FW01 configuration is exported by hand after changes; nothing schedules it. The old VMware snapshot of FW01 from after installation was deleted in Phase 20; FW01 has no snapshot.
- DC01's System State backup has never been restored (no DC01 restores in this lab); the network target keeps one copy.
- The built-in Administrator is still used for configuration work, including local administration on WKS-002, and is the only member of Schema Admins. Best practice keeps Schema Admins empty except during a schema change.
- The DSRM password on DC01 is not managed by Windows LAPS (D-062).
- A Domain Admin can grant itself LAPS decryption; this is logged, but it is accountability, not a boundary (D-063).
- The help desk can add any user, including its members' own standard accounts, to a department group; mitigated by audit (D-060).
- DHCP is unavailable for about 2.5 minutes after DC01 starts (D-058).
- No Remote Assistance and no inbound RPC management on workstations (D-067). The TCP 135 block is proven workstation to workstation; TCP/UDP 7680 only by policy state, because nothing listens on it.
- SMB on FS01 is not limited by source at host level; the limit is the OPNsense USERS rule (Phase 12, Phase 13).
- A user in two department groups gets only one `T:` (D-047 update).
- With fast logon optimisation, group changes reach the local token and drive mappings one logon late; an open SMB session keeps its access until it is closed (D-072, D-073).
- Windows Server Backup keeps one copy on BK01, for FS01 and for DC01; version history for FS01 depends on Shadow Copies on the same disk as the data (D-081). Whether an interrupted backup destroys the previous copy is not tested.
- Backups run only while the lab is running; FS01's system volume is not backed up. See [Recovery objectives](#recovery-objectives).
- BK01 holds the only off-host copies and is not backed up itself. It holds the AD database and is separated as a Tier 0 asset (D-082, D-089).
- A station that has decrypted BK01's LAPS password once kept decrypting it after leaving `GG_T0_ADMINS`, even after a reboot, so reads from WKS-001 no longer leave 4728/4729 (LL-110). In production the break-glass read would be done from a dedicated Tier 0 administration workstation.
- Account Operators keeps its default rights to create and delete users, groups and computers on `OU=Servers` and, as reported, on `OU=Tier0Servers`; the group is empty and must stay empty (D-089).
- No immutable backup copy: `DC01$` and `svc-backup` can delete their own backups.
- `svc-backup` can read all FS01 data; it cannot log on locally or by RDP (D-088), but its password still allows batch and network logon.
- Whether a computer object created by a delegated role carries explicit entries for its creator is open; `OWNER RIGHTS` does not remove such entries (D-070 updates of 2026-12-06 and 2026-12-12).
- Folder renames and deletions on FS01 cannot be attributed: File System auditing is off; File Share auditing covers only changes to shares (INC004, D-087).
- After a missed 21:30, the DC01-Backup task can start about 20 s after BK01; the copy has always succeeded, but a retry is not implemented (D-084 update).
- `Start-WBBackup` with the saved policy fails from a remote session; cause not proven (LL-102).
- Scheduled task triggers across the change to BST are not tested (D-078).
