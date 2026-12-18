# winops-it-support-lab

> **Status: build in progress — Phase 19 of 20 complete.** This README is a placeholder until the build is finished. The [build log](docs/build-log.md) is the current record of progress.

## Purpose

A small-business Windows environment built, broken and recovered in a home lab, documented from the perspective of a Windows support engineer or junior sysadmin. The aim is to show not only how the environment is built, but why it is built that way, how faults are investigated and how each result is proven.

The lab is the first of three related repositories using the same environment:

| Repository | Role | Focus |
|---|---|---|
| **winops-it-support-lab** (this one) | Windows Support / Junior Sysadmin | Build, troubleshoot and recover |
| winops-noc-monitoring-lab | NOC Analyst | Monitor, triage and escalate |
| winops-security-lab | Junior SOC Analyst | Detect and investigate |

## Environment

VMware Workstation Pro on a Windows host. Active Directory domain `ad.paknaoo.test`.

| Segment | Subnet | Purpose |
|---|---|---|
| USERS | 10.20.10.0/24 | Workstations |
| SERVERS | 10.20.20.0/24 | Domain controller and file server |
| BACKUP | 10.20.30.0/24 | Backup server, backup traffic only |
| MGMT | 10.20.40.0/24 | Management, later monitoring and security tooling |

OPNsense (FW01) routes and filters between all segments. Full details: [architecture](docs/architecture.md).

| Component | State |
|---|---|
| FW01 — OPNsense | Restrictive alias-based policy with a logged default deny on each interface; web GUI and key-only SSH on MGMT only; DHCP relay for USERS; encrypted configuration export kept off the lab, full restore tested |
| DC01 — Windows Server 2025 Core | AD DS, DNS, DHCP and NTP for the domain; OU structure, groups and 25 users; delegated help desk and systems administration roles, no standing Domain Admins; changes to the managed OU audited; AD Recycle Bin enabled; System State backed up weekly and GPOs and DHCP daily to BK01 |
| WKS-001 — Windows 11 | Joined to the domain; RSAT, the only WinRM source for servers, evidence collection point; local administrator password managed by Windows LAPS |
| Group Policy | Password and lockout policy, advanced audit with file share auditing on FS01, workstation baseline and firewall, screen lock and machine inactivity limit, WinRM restriction, drive mappings, Windows LAPS, no interactive logon for the backup account, systems administrators as local administrators on member servers (not Tier 0) |
| FS01 — Windows Server 2025 Core | File server: `Company` and `Departments` shares with AGDLP permissions and Access-Based Enumeration; Shadow Copies twice each evening and a nightly Windows Server Backup to BK01 |
| WKS-002 — Windows 11 | Staff workstation joined by the help desk; configured by Group Policy alone |
| BK01 — Windows Server 2025 Core | Backup target on the BACKUP segment: shares for FS01's backup, DC01's System State and configuration exports, and a backup status marker; reachable only from FS01 and DC01 (SMB) and WKS-001 (administration). Holds the AD database, so it sits in its own Tier 0 OU, and its local administrator password can be decrypted only by a Tier 0 group that is kept empty |

## Backup and recovery

Two layers for file data (Shadow Copies on FS01 and Windows Server Backup to BK01), a weekly System State and daily GPO and DHCP backups of DC01 on BK01, and an encrypted FW01 configuration export with a tested restore. Each copy on BK01 is written by its own account with no password: `svc-backup` for FS01, the computer account `DC01$` for DC01. The [recovery objectives](docs/architecture.md#recovery-objectives) record what the lab achieves — measured, estimated or untested — and its limits: one copy per backup on the network target, no off-site or immutable copy, and a domain controller restore that is not tested. Deleted AD objects come back from the AD Recycle Bin, with their group membership.

## How this repository is organised

- [docs/build-log.md](docs/build-log.md) — what was done in each phase, with links to evidence
- [docs/decisions.md](docs/decisions.md) — design decisions, with the alternatives that were rejected
- [docs/lessons-learned.md](docs/lessons-learned.md) — what went wrong or surprised, and what changed
- [docs/architecture.md](docs/architecture.md) — the current design
- `evidence/` — validation for each phase: check, command, expected and actual result, with output and screenshots
- `scripts/` — PowerShell used to build the environment; idempotent and without secrets. [`16-New-BackupInfrastructure.ps1`](scripts/16-New-BackupInfrastructure.ps1) has been run against the existing configuration and against deliberate drift; a build from scratch (new account, raw disk, new shares), a rewrite of the backup policy with its password prompt and the re-registration of its two scheduled tasks have not been executed. [`17-Start-DC01Backup.ps1`](scripts/17-Start-DC01Backup.ps1) is the DC01 backup script as deployed, run by a scheduled task. [`18-Set-AuditAndTier0.ps1`](scripts/18-Set-AuditAndTier0.ps1) has been run on the existing configuration, after deliberate drift and again on the result; [`19-Set-ServerAdminsGpo.ps1`](scripts/19-Set-ServerAdminsGpo.ps1) has been run from scratch, on its own result, after a removed link and again
- `incidents/` — troubleshooting case studies, including five real faults from the build — [INC001](incidents/INC001-locked-account.md) (a locked administrative account), [INC002](incidents/INC002-apipa-dhcp-relay.md) (DHCP blocked by the firewall), [INC008](incidents/INC008-gpupdate-computer-policy-hang.md) (a hung Group Policy refresh), [INC012](incidents/INC012-dhcp-server-not-authorised-at-boot.md) (a DHCP server unauthorised after start-up), [INC010](incidents/INC010-winrm-access-denied-sysadmins.md) (systems administrators denied WinRM on a member server) — and simulated faults: [INC003](incidents/INC003-dns-server-wrong-dhcp-option.md) (a wrong DNS server from DHCP), [INC004](incidents/INC004-department-drive-folder-renamed.md) (a department drive pointing to a renamed folder), [INC005](incidents/INC005-share-permission-read-only.md) (a read-only share), [INC006](incidents/INC006-gpo-not-applied-computer-read.md) (a user GPO that computers could no longer read), [INC007](incidents/INC007-wrong-group-membership.md) (a wrong group membership), [INC009](incidents/INC009-deleted-file-recovery.md) (a deleted folder restored from backup) and [INC011](incidents/INC011-kerberos-time-skew.md) (a workstation clock 30 minutes ahead)

## Planned

Phase 20: the final README.
