# winops-it-support-lab

> **Status: complete — Phase 20 of 20, December 2026.** Built between 2026-10-06 and 2026-12-18; the lab is no longer being extended.

A small-business Windows environment built, broken and recovered in a home lab, and documented the way a Windows support engineer or junior systems administrator would document it: why each part is built the way it is, how faults were investigated, and how every result was proven.

Every claim in this repository links to evidence: a validation table for each phase, with the command, the expected and actual result, trimmed output and screenshots. Where something was not captured, measured or tested, the documents say so.

## What this lab demonstrates

- **Active Directory administration:** OU design, AGDLP groups, 25 users, delegated help desk and systems administration roles with separate `adm-` accounts outside Domain Admins, Windows LAPS per tier, AD Recycle Bin with a tested restore.
- **Group Policy:** password and lockout policy, advanced audit, workstation baseline and firewall, screen lock, drive mappings with item-level targeting, user-rights and Restricted Groups policies written and verified file by file.
- **Networking:** four segments behind an OPNsense firewall, an alias-based default-deny policy with logging, DHCP relay, DNS forwarding, NTP hierarchy — and troubleshooting by OSI layer.
- **File services:** SMB shares with NTFS permissions, access-based enumeration, Shadow Copies.
- **Backup and recovery:** two backup layers for files, System State of the domain controller, GPO and DHCP exports, an encrypted firewall configuration export — each restore tested where the lab allows, with honest recovery objectives.
- **Security hardening:** a Tier 0 boundary around the backup server, audit verified by before-and-after tests, service accounts limited to the logon types they need.
- **Troubleshooting and documentation:** 12 incidents written up as case studies, 93 design decisions with rejected alternatives, 118 lessons learned, idempotent PowerShell scripts.

## Environment

VMware Workstation Pro 25H2 on a Windows host. Active Directory domain `ad.paknaoo.test` (NetBIOS `PAKNAOO`). Evaluation editions of Windows Server 2025 (Server Core) and Windows 11 Enterprise.

```mermaid
flowchart LR
    host["Windows host<br/>10.20.40.1"]
    mgmt["MGMT<br/>10.20.40.0/24"]
    fw["FW01 — OPNsense<br/>default deny, logged"]
    subgraph USERS["USERS 10.20.10.0/24"]
        wks1["WKS-001<br/>admin workstation"]
        wks2["WKS-002<br/>staff workstation"]
    end
    subgraph SERVERS["SERVERS 10.20.20.0/24"]
        dc["DC01<br/>AD DS, DNS, DHCP, NTP"]
        fs["FS01<br/>file server"]
    end
    subgraph BACKUP["BACKUP 10.20.30.0/24"]
        bk["BK01<br/>backup target, Tier 0"]
    end
    host --- mgmt --- fw
    fw --- USERS
    fw --- SERVERS
    fw --- BACKUP
    fw --- wan(["Internet (NAT)"])
```

| Component | Role |
|---|---|
| FW01 — OPNsense | Routing and filtering between all segments; alias-based policy, every interface ending in a logged default deny; web GUI and key-only SSH on MGMT only; DHCP relay for USERS; DNS forwarder; encrypted configuration export kept off the lab, full restore tested |
| DC01 — Windows Server 2025 Core | AD DS, DNS, DHCP and NTP for the domain; System State backed up weekly and GPOs and DHCP daily to BK01 |
| FS01 — Windows Server 2025 Core | `Company` and `Departments` shares with AGDLP permissions and access-based enumeration; Shadow Copies twice each evening; nightly Windows Server Backup to BK01 |
| BK01 — Windows Server 2025 Core | Backup target on its own segment; holds the AD database, so it sits in its own Tier 0 OU and its local administrator password can be decrypted only by a Tier 0 group that is kept empty |
| WKS-001 — Windows 11 | Administration workstation: RSAT, the only WinRM source for servers, the single evidence collection point |
| WKS-002 — Windows 11 | Staff workstation joined by the help desk and configured by Group Policy alone |

Full design: [docs/architecture.md](docs/architecture.md).

## Featured case studies

### Backup and recovery — how do we know the backups work?

Files on FS01 have two layers: Shadow Copies on the same disk for quick self-service restores, and Windows Server Backup to BK01 for the loss of the disk or the server. DC01's System State, the GPOs, the DHCP configuration and the firewall configuration each have their own off-host copy, written by a narrowly scoped account; the DC01 copies are written by the computer account, with no password anywhere.

Restores were tested rather than assumed: a deleted folder came back from Windows Server Backup with matching hashes, owner and permissions ([INC009](incidents/INC009-deleted-file-recovery.md)); a GPO was restored into a test GPO with identical settings; the firewall configuration was restored twice, with 22 seconds without traffic; a deleted group came back from the AD Recycle Bin with its membership. Testing also found a real fault — a missed backup that caught up at start-up before its target was running — fixed by changing the start-up order (D-083, LL-103).

| Asset | RPO | RTO | Status |
|---|---|---|---|
| FS01 files (Windows Server Backup) | Last 21:00 run, or the next start-up if missed | Single folder: minutes | Measured |
| AD (System State, every 7 days) | Up to 7 days | Restore in DSRM | Untested — DC01 is not restored in this lab |
| Deleted AD objects (Recycle Bin) | The moment of deletion | Minutes | Restore tested |
| FW01 configuration | Last export | About 1 minute; 22 s without traffic | Measured |

The full table, with its limitations — one copy per backup on the network target, no off-site or immutable copy, a single domain controller — is in [Recovery objectives](docs/architecture.md#recovery-objectives). Evidence: [Phase 16](evidence/phase-16-backup/validation.md), [Phase 17](evidence/phase-17-backup-recovery/validation.md).

### INC012 — DHCP server not authorised after the domain controller starts (real fault)

After a lab start, WKS-001 had an APIPA address and no domain. The investigation checked the path layer by layer first — the adapter, the firewall rule passing the broadcasts, the relay forwarding 48 requests to DC01 without a reply — and then found the cause in the DHCP server's own events: it checked its authorisation in AD ten seconds after starting, before AD DS was ready, marked itself unauthorised and ignored clients for an hour. The fault came back at a later start, which confirmed the race between two services on one machine. Fixed with a delayed start of the DHCP Server service (D-058). [Case study](incidents/INC012-dhcp-server-not-authorised-at-boot.md)

### INC010 — WinRM access denied for a systems administrator (real finding)

A systems administrator could read FS01's local administrator password but could not manage FS01 with their own account. The Security log showed a successful network logon, so authentication worked and the denial was authorisation at the WinRM endpoint. Instead of adding the role to Domain Admins, a Restricted Groups policy made it a local administrator of the member servers only; negative tests proved that the backup server and the domain controller stayed out of reach (D-093). [Case study](incidents/INC010-winrm-access-denied-sysadmins.md)

### INC003 — DNS failure on a workstation (simulated)

After a restart, a user's drives were disconnected and Group Policy reported *lack of network connectivity to a domain controller* — yet TCP to the domain controller worked. Checking layer by layer pointed to name resolution; the firewall log showed the client querying an address with no DNS server; the cause was a wrong DNS server option on the workstation's DHCP reservation. [Case study](incidents/INC003-dns-server-wrong-dhcp-option.md)

## All incidents

| Incident | Type | Summary |
|---|---|---|
| [INC001](incidents/INC001-locked-account.md) | Real | Locked administrative account |
| [INC002](incidents/INC002-apipa-dhcp-relay.md) | Real | New workstation on APIPA: DHCP request blocked by the firewall |
| [INC003](incidents/INC003-dns-server-wrong-dhcp-option.md) | Simulated | Wrong DNS server from DHCP; drives and Group Policy fail |
| [INC004](incidents/INC004-department-drive-folder-renamed.md) | Simulated | Department drive shown as `OK` but pointing to a renamed folder |
| [INC005](incidents/INC005-share-permission-read-only.md) | Simulated | Users can open but not save: share permission set to Read |
| [INC006](incidents/INC006-gpo-not-applied-computer-read.md) | Simulated | User GPO scoped to a group stops applying (computer read access, MS16-072) |
| [INC007](incidents/INC007-wrong-group-membership.md) | Simulated | Wrong group membership exposes Finance data |
| [INC008](incidents/INC008-gpupdate-computer-policy-hang.md) | Real | `gpupdate` hangs on computer policy after a firewall change |
| [INC009](incidents/INC009-deleted-file-recovery.md) | Simulated | Deleted folder restored from Windows Server Backup |
| [INC010](incidents/INC010-winrm-access-denied-sysadmins.md) | Real | Systems administrators denied WinRM on a member server |
| [INC011](incidents/INC011-kerberos-time-skew.md) | Simulated | Workstation clock 30 minutes ahead: the user saw nothing, the DC logged Kerberos failures |
| [INC012](incidents/INC012-dhcp-server-not-authorised-at-boot.md) | Real | DHCP server unauthorised after DC01 starts |

Each case study follows the same structure: issue, state before, symptoms, investigation, OSI layer, root cause, resolution, validation and follow-up.

## Security design

- **Administrative model:** daily accounts and separate `adm-` accounts; help desk and systems administration roles delegated per OU; `MachineAccountQuota` 0; `OWNER RIGHTS` limited on computer objects (D-059 – D-061, D-070).
- **Windows LAPS per tier:** workstations decryptable by the help desk, member servers by systems administrators, the backup server only by an empty Tier 0 group, so every read requires a visible group change (D-063, D-089). A known limitation is documented honestly: a station that had decrypted once kept decrypting after leaving the group (LL-110).
- **Tier 0 boundary:** BK01 holds the AD database, so it was moved to its own OU with no delegation to the support roles; Domain Admins own it (D-082, D-089).
- **Least privilege for backup accounts:** the FS01 backup account is a local Backup Operator on FS01 only and cannot log on locally or by RDP; the DC01 backup runs as the computer account, with no password anywhere (D-080, D-082, D-088).
- **Audit verified, not assumed:** creating and deleting an OU left no trace until a SACL was added, proven by the same test before and after; share changes on FS01 now record who changed what, with the old and new permissions (D-086, D-087).
- **Network:** default deny on every firewall interface, administrative ports to servers only from WKS-001, host management of the firewall only from MGMT (D-035, D-050, D-051, D-054, D-055).

## Known limitations

- One domain controller; its System State backup has never been restored.
- One copy per backup on the network target; no off-site or immutable copy; all VMs on one host and one SSD.
- No monitoring system: the backup status marker and the logs are checked by hand.
- Folder renames and deletions on FS01 cannot be attributed: file system auditing is off.
- The built-in Administrator is still used for configuration work; the DSRM password is not managed by Windows LAPS.
- Open observations without a proven cause are listed as such in the validation pages, and in [Known gaps](docs/architecture.md#known-gaps).

## How to read this repository

| Where | What |
|---|---|
| [docs/architecture.md](docs/architecture.md) | The current design: networks, firewall policy, each machine, AD, Group Policy, backup, recovery objectives, known gaps |
| [docs/decisions.md](docs/decisions.md) | 93 design decisions, each with context, the decision, the alternatives rejected and the consequences; later corrections are separate dated entries |
| [docs/lessons-learned.md](docs/lessons-learned.md) | What went wrong or surprised, what changed, and the takeaway |
| [docs/build-log.md](docs/build-log.md) | One entry per phase, with dates, commit and links to evidence |
| `evidence/phase-NN-*/validation.md` | Per phase: check, command, expected and actual result; notes; evidence not captured; trimmed output; screenshots |
| `incidents/` | The 12 case studies and their screenshots |
| `scripts/` | PowerShell used to build and verify the environment: idempotent, no secrets, output marked `[=]` already in place, `[+]` changed, `[!]` needs attention |

A good starting path: this page → [architecture](docs/architecture.md) → one case study → the validation page it links to.

**Scripts:** [`07-New-ADStructure.ps1`](scripts/07-New-ADStructure.ps1) (OUs, groups, users), [`12-New-FileShareGroups.ps1`](scripts/12-New-FileShareGroups.ps1) and [`12-New-FileShares.ps1`](scripts/12-New-FileShares.ps1) (AGDLP and shares), [`14-Set-ADDelegation.ps1`](scripts/14-Set-ADDelegation.ps1) and [`14-New-LapsGpos.ps1`](scripts/14-New-LapsGpos.ps1) (delegation and LAPS), [`16-New-BackupInfrastructure.ps1`](scripts/16-New-BackupInfrastructure.ps1) (FS01 backup and BK01 shares), [`17-Start-DC01Backup.ps1`](scripts/17-Start-DC01Backup.ps1) (DC01 backup task, as deployed), [`18-Set-AuditAndTier0.ps1`](scripts/18-Set-AuditAndTier0.ps1) (audit and Tier 0), [`19-Set-ServerAdminsGpo.ps1`](scripts/19-Set-ServerAdminsGpo.ps1) (Restricted Groups). The later scripts were tested against the existing state, after deliberate drift and on a repeat run; what was not executed is stated in each validation page.

## Evidence handling and sanitisation

- Raw PowerShell transcripts stay in `evidence-raw/` and never enter the repository (`evidence/**/*.txt` is ignored); validation pages carry trimmed output only.
- Never committed: firewall configuration exports (`*.xml`), GPO backups, DHCP exports, `.vmx` files of encrypted VMs (key material), the firewall SSH key, Windows LAPS and DSRM passwords. LAPS evidence shows metadata and decryption status only.
- Host prompts are shortened to `PS>`, and the host's name, account and user paths are masked, in text and on screenshots. A final audit of all text and an OCR pass over every screenshot found and masked one host path missed earlier (LL-118).
- Security identifiers of the lab's test domain appear in some outputs and in raw GPO reports. They identify objects in an isolated test domain and are not secrets; later validation pages shorten them to `S-1-5-21-…`.

## Licence

[MIT](LICENSE)
