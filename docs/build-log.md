# Build Log

Chronological record of the lab build, one entry per phase. Each entry links to its validation evidence and commit.
Design rationale is recorded in [decisions.md](decisions.md); unexpected findings in [lessons-learned.md](lessons-learned.md).

---

## Phase 00 — Repository scaffold

**Date:** 2026-10-06 · **Commit:** `abe4bb0` · **Evidence:** [phase-00-scaffold/validation.md](../evidence/phase-00-scaffold/validation.md)

- Created the repository structure: `docs/`, `incidents/`, `evidence/`, `scripts/`.
- Added `.gitignore` excluding raw evidence (`evidence-raw/`), OPNsense XML configuration exports and VMware VM artefacts.
- Added a README skeleton with section headings only; content follows as evidence is collected.
- Recorded **D-001**: host management access restricted to the MGMT segment — see [decisions.md](decisions.md). MGMT was planned as VMnet40 and became VMnet15 in Phase 01.
- Validated that raw evidence is excluded from Git and that tracked files match the planned structure.
- Added `.gitattributes` to normalise line endings (LF for Markdown, CRLF for PowerShell) — commit `b2c2648`.

## Phase 01 — VMware virtual networks

**Date:** 2026-10-11 · **Commit:** `859034b` · **Evidence:** [phase-01-vmware-networks/validation.md](../evidence/phase-01-vmware-networks/validation.md)

- Created four host-only VMnets in Virtual Network Editor (VMware Workstation Pro 25H2), renamed with a `winops-` prefix: VMnet12 `winops-users`, VMnet13 `winops-servers`, VMnet14 `winops-backup`, VMnet15 `winops-mgmt`.
- Disabled VMware DHCP on all four; addressing will come from OPNsense and DC01.
- Connected a host virtual adapter to `winops-mgmt` only (10.20.40.1/24), in line with D-001.
- Left VMnet8 (NAT, 192.168.126.0/24, gateway 192.168.126.2) unchanged as the WAN for FW01.
- Confirmed that no existing network on the host overlaps 10.20.0.0/16.
- Updated **D-001** (MGMT is VMnet15, not VMnet40) and recorded **D-002**: named host-only VMnets for all lab segments — see [decisions.md](decisions.md).

## Phase 02 — FW01 OPNsense base build

**Date:** 2026-10-14 · **Commit:** `c0bc127` · **Evidence:** [phase-02-opnsense-base/validation.md](../evidence/phase-02-opnsense-base/validation.md)

- Built the FW01 VM: 2 GB RAM, 2 vCPU, 20 GB thin disk, BIOS, five vmxnet3 adapters with static MAC addresses; sound, USB and printer devices removed.
- Installed OPNsense 26.7 on UFS (**D-003**) and updated to 26.7.7. Hostname `FW01.ad.paknaoo.test`, time zone Europe/London.
- Assigned interfaces by MAC address after finding that FreeBSD's `vmxN` order differs from the `.vmx` adapter order (LL-003): WAN, MGMT (LAN), USERS, SERVERS, BACKUP, with gateway `.254` on each internal segment.
- Set IPv6 to None on all interfaces (**D-004**), which also resolved a misleading form error (LL-004).
- Configured Unbound as a recursive resolver with no DHCP-supplied upstream DNS; disabled "Block private networks" on WAN, kept "Block bogon networks" (**D-005**).
- Confirmed Dnsmasq is disabled with no DHCP ranges (**D-006**).
- Validated web GUI access from the host through MGMT only.
- Took VMware snapshot `FW01-phase02-baseline` as a build rollback point (not a backup).

## Phase 03 — Routing and build-time firewall rules

**Date:** 2026-10-15 · **Commit:** `eb9b61d` · **Evidence:** [phase-03-routing-rules/validation.md](../evidence/phase-03-routing-rules/validation.md)

- Verified the routing table: the four lab segments are directly connected and the default route points to the VMware NAT gateway on WAN.
- Added temporary logged pass rules on USERS and SERVERS, limited to each segment's own network and prefixed `TEMP-BUILD:` (**D-007**). BACKUP stays on default block until Phase 16; MGMT keeps the default LAN allow rule until Phase 13.
- Verified automatic Source NAT translates all lab networks to the WAN address.
- Checked that Unbound listens on all interfaces with no restrictive access lists, so DC01 can use it as its forwarder.
- Deferred end-to-end forwarding tests to Phases 04 and 09, when end hosts exist (**D-008**); open checks are tracked in the Phase 03 validation.

## Phase 04 — DC01 build (Server Core)

**Date:** 2026-10-15 · **Commit:** `d0905fe` · **Evidence:** [phase-04-dc01-build/validation.md](../evidence/phase-04-dc01-build/validation.md)

- Built the DC01 VM: Windows Server 2025 Standard Evaluation, Server Core, UEFI with Secure Boot, 2 GB RAM, 2 vCPU, 60 GB thin NVMe disk, one e1000e adapter on `winops-servers`. Sound, USB, printer and, after installation, the CD/DVD drive were removed.
- Moved the adapter from host-only to `winops-servers` before first boot (LL-008).
- Installed VMware Tools (Typical) and disabled host time synchronisation (**D-009**).
- Configured DC01 in sconfig: computer name, remote management enabled, remote desktop disabled, updates set to download only, static IP 10.20.20.10/24 with gateway and temporary DNS 10.20.20.254 (Unbound on FW01) until promotion in Phase 05.
- Installed all available Windows updates before promotion (**D-010**); the first round took over an hour (LL-009).
- Validated the SERVERS path end to end: gateway, internet through source NAT, DNS through Unbound and HTTPS. This closed Phase 03 deferred checks D1–D4.
- Reviewed the TEMP-BUILD log and recorded unplanned NTP and NetBIOS traffic as input for Phases 06 and 13 (LL-011).
- Deviation from plan: the disk is 60 GB (the wizard default for Server 2025) instead of 40 GB; kept because the disk is thin-provisioned.
- Closed on 2026-10-17: no outstanding updates and time zone `GMT Standard Time` confirmed.

## Phase 05 — AD DS and DNS

**Date:** 2026-10-17 · **Commit:** `444efc8` · **Evidence:** [phase-05-adds-dns/validation.md](../evidence/phase-05-adds-dns/validation.md)

- Took VMware snapshot `DC01-phase04-pre-promotion` with the VM powered off — the last point at which restoring DC01 from a snapshot is safe.
- Installed the AD DS role and promoted DC01 to the first domain controller of a new forest, `ad.paknaoo.test` (NetBIOS `PAKNAOO`), with integrated DNS and the default Windows 2025 functional levels. The DSRM password was entered through `Read-Host -AsSecureString`.
- Kept the built-in `PAKNAOO\Administrator` as a break-glass account; named admin accounts follow in Phase 07.
- Set the DC01 DNS client to its own address, then loopback (**D-013**).
- Kept Unbound on FW01 as the only forwarder and disabled root hints, which promotion had left on (**D-011**, LL-015).
- Created AD-integrated reverse zones for all four segments and registered DC01's PTR record (**D-012**).
- Recorded that IPv6 stays enabled in Windows on DC01 (amendment to **D-004**).
- Validated domain, forest, services, SYSVOL, forward, reverse and SRV lookups, and external resolution.
- Investigated a `dcdiag` DFSREvent failure; it was caused by events logged during promotion (LL-014). A clean re-run is due at the start of Phase 07.
- Treated a DSRM password exposed in a failed attempt as compromised and set a new one (LL-013).
- Removed a host transcript committed to `evidence/` by mistake, amended the phase commit and added `evidence/**/*.txt` to `.gitignore` (LL-016).

## Phase 06 — NTP

**Date:** 2026-10-20 · **Commit:** `a7e956e` · **Evidence:** [phase-06-ntp/validation.md](../evidence/phase-06-ntp/validation.md)

- Recorded the starting state: DC01 served its own hardware clock while reporting stratum 1 (LL-017).
- With DC01 powered off, disabled every VMware time synchronisation event in `DC01.vmx` (**D-015**).
- Configured DC01 as PDC emulator to sync from three `pool.ntp.org` peers in client mode and marked it as a reliable time source (**D-014**).
- Validated source, peers, configuration and a clock offset in the tens of milliseconds, and confirmed in the FW01 log that NTP now goes to the pool instead of the Windows default server.
- Consolidated the two earlier DC01 snapshots, including `DC01-phase04-pre-promotion`, after spotting the delta disk in `DC01.vmx` (LL-018).
- Took the temporary snapshot `DC01-phase06-temp-pre-join`, to be deleted before the first domain join in Phase 09 (**D-016**, LL-019).
- Set the session routine: start order FW01 → DC01 → servers → workstations, `w32tm /resync` on DC01 at the start of each session, clean shutdown only.
- Noted NetBIOS datagram broadcasts (UDP 138) as further input for the Phase 13 policy.

## Phase 07 — OUs, groups and users

**Date:** 2026-10-22 · **Commit:** `ba25127` · **Evidence:** [phase-07-ou-groups-users/validation.md](../evidence/phase-07-ou-groups-users/validation.md)

- Re-ran `dcdiag /q` on DC01: clean, which closes the Phase 05 DFSREvent check.
- Wrote and ran [`scripts/07-New-ADStructure.ps1`](../scripts/07-New-ADStructure.ps1) as `PAKNAOO\Administrator` (**D-020**). The script was copied to DC01 through the VMware clipboard and checked for completeness (LL-020).
- Created the `PAKNAOO` OU tree, 17 OUs, all protected from accidental deletion (**D-017**).
- Created seven global security groups and the `DG_ALL_STAFF` distribution group; domain local groups follow in Phase 12 (**D-021**).
- Created 25 standard users across six departments and four `adm-` accounts with no privileged group membership (**D-019**).
- Created leaver `peter.dunn` in its post-offboarding state: disabled, in Disabled Objects, no group membership.
- Redirected new computer accounts to the Workstations OU with `redircmp` (**D-018**).

## Phase 08 — DHCP and relay

**Date:** 2026-10-22 · **Commit:** `eeab38d` · **Evidence:** [phase-08-dhcp-relay/validation.md](../evidence/phase-08-dhcp-relay/validation.md)

- Installed the DHCP role on DC01, created the DHCP security groups by hand (LL-024) and authorised the server in AD.
- Created service account `svc-dhcp-dns` in Service Accounts and set it as the DHCP credential for DNS updates; secure dynamic updates confirmed on the forward and USERS reverse zones (**D-023**).
- Created the USERS scope 10.20.10.100–.199 with an 8-day lease (**D-024**) and options for router 10.20.10.254, DNS 10.20.20.10 and domain `ad.paknaoo.test` (**D-025**).
- Configured the DHCP relay on FW01 from USERS to DC01; it started only after Apply (**D-022**, LL-022).
- Validated server, scope, options and relay. Client-side checks (lease, server record, relay traffic, DNS registration) are deferred to the start of Phase 09.
- Recorded that the Phase 13 policy must allow DHCP between FW01 and DC01.

## Phase 09 — WKS-001, domain join and RSAT

**Date:** 2026-10-25 · **Commit:** `5cc04fa` · **Evidence:** [phase-09-wks001-domain-join/validation.md](../evidence/phase-09-wks001-domain-join/validation.md) · **Incident:** [INC002](../incidents/INC002-apipa-dhcp-relay.md)

- Deleted the temporary DC01 snapshot before the first domain join, as D-016 required.
- Built WKS-001: Windows 11 Enterprise Evaluation, UEFI with Secure Boot, vTPM with partial encryption (**D-027**), 4 GB RAM, 2 vCPU, 64 GB thin NVMe disk, Intel 82574L adapter on `winops-users`; sound and printer removed, USB controller kept for input devices. VMware time synchronisation disabled as on DC01.
- Completed setup with the local account `wksadmin` and no Microsoft account (**D-028**); installed VMware Tools, set UK time zone, applied updates and renamed the computer to WKS-001.
- Hit a real fault: the first client got an APIPA address because the firewall dropped DHCP requests from 0.0.0.0. Fixed with a permanent DHCP rule on USERS (**D-026**); documented as INC002 (LL-025, LL-026).
- Joined WKS-001 to `ad.paknaoo.test` with the break-glass account (**D-029**); it landed in the Workstations OU, takes its time from DC01 and registered A and PTR records.
- Installed RSAT for AD DS, DNS, DHCP and Group Policy and confirmed remote management of DC01 over WinRM.
- Set up WKS-001 as the single evidence collection point, with server transcripts pulled over WinRM and a temporary Shared Folder to the host (**D-030**).
- Removed the exposed Phase 05 DSRM string from the DC01 transcript and PowerShell history, and cleaned the copy (LL-029).
- Closed the deferred checks of Phase 03 (USERS ↔ SERVERS) and Phase 08 (DHCP end to end).

## Phase 10 — Group Policy

**Dates:** 2026-10-27 and 2026-10-28 · **Commit:** `f04fa5e` · **Evidence:** [phase-10-gpo/validation.md](../evidence/phase-10-gpo/validation.md)

From this phase all work runs from WKS-001, with DC01 managed over WinRM.

**Session 1 — 2026-10-27**

- Reserved 10.20.10.100 for WKS-001 in DHCP, because the WinRM restriction depends on that address.
- Created the ADMX Central Store in SYSVOL from WKS-001's templates.
- Set the password and lockout policy in the Default Domain Policy: 14 characters, complexity, no expiry, history 24, lockout after 5 attempts for 15 minutes (**D-032**).
- Created GPO-Audit-Policy at the domain root with advanced audit, process command lines, Script Block Logging and a 256 MB Security log (**D-033**); validated with real events for a failed logon, an account lifecycle, process creation and PowerShell.
- Created GPO-WKS-Security-Baseline with ten hardening settings and Windows Update (**D-034**); all ten verified on WKS-001.
- Created GPO-WKS-Firewall: all profiles on, inbound Block, drop logging, ICMP from the lab (**D-036**). Proved inbound blocking with WFP 5152 events; the drop log stays empty (open issue).
- Created GPO-USR-Screen-Lock on the Users OU (**D-037**) and checked it as a standard user.
- Found and fixed two settings missing from GPOs during validation (LL-031).
- GPOs were created and linked with PowerShell; security settings were edited in GPMC (**D-031**).

**Session 2 — 2026-10-28**

- Created GPO-SRV-WinRM-Restriction (**D-035**), linked it to the Servers OU, checked the report, then linked it to the Domain Controllers OU.
- Proved the restriction from both sides: WKS-001 still manages DC01; the host on MGMT can ping DC01 but no longer reach port 5985. The host used a temporary route for the test (**D-038**, LL-034).
- Confirmed the applied GPOs on WKS-001 and DC01, exported a report of all seven GPOs and backed them up (backup kept out of the repository).

**Session 3 — 2026-10-29 (fixes after documentation review)** · **Commit:** `35a3026`

- Verified the lab ICMP rule directly in the GPO store: no authentication required, and it is the only rule admitting ping. The report line suggesting otherwise was misleading (LL-042).
- Found that Domain-profile firewall state and logging were set only in the legacy Administrative Templates; removed them and configured logging in Advanced Security only (**D-039**, LL-039).
- Showed that drops to ports without a listener are not written to `pfirewall.log`; a drop to port 445 was logged (LL-040). The empty-log issue is resolved.
- Found that local rules open TCP 135 and 7680 on WKS-001 to the whole lab (**D-036 update**, LL-041).
- Found that removing the legacy settings had also removed the GPO's Domain-profile firewall state; set it in the GPO store with `Set-NetFirewallProfile -GPOSession` and verified all three profiles from the GPO and on WKS-001. All Phase 10 open issues are closed.

## Phase 11 — FS01 build and domain join

**Date:** 2026-10-29 · **Commit:** `9a24d8b` · **Evidence:** [phase-11-fs01-build/validation.md](../evidence/phase-11-fs01-build/validation.md)

- Built FS01: Windows Server 2025 Standard Evaluation, Server Core, UEFI with Secure Boot, 2 GB RAM, 2 vCPU, Intel 82574L adapter on `winops-servers`, NVMe system disk of 60 GB and a separate 40 GB data disk added after the wizard (**D-040**, LL-044). VMware time synchronisation disabled as on DC01; VMware Tools installed.
- Configured FS01 in sconfig: name, static IP 10.20.20.20/24, gateway 10.20.20.254, DNS 10.20.20.10, UK time zone, remote desktop off, remote management on.
- Installed all updates before the join, with memory raised to 12 GB for the first round and returned to 2 GB afterwards (LL-045).
- Created the `D:` data volume, selecting the disk by its RAW state (LL-047).
- Pre-staged the computer account in the Servers OU, then joined FS01 to the domain (**D-041**). No snapshot was taken (**D-042**).
- Validated membership, secure channel, time source, DNS records and server-only GPOs, and proved the WinRM restriction from both sides: WKS-001 manages FS01; DC01 is blocked, with WFP 5152 drops on a listening port (LL-046).

## Phase 12 — SMB shares, NTFS permissions and AGDLP

**Date:** 2026-10-30 · **Commit:** `1d8a8ac` · **Evidence:** [phase-12-smb-ntfs-agdlp/validation.md](../evidence/phase-12-smb-ntfs-agdlp/validation.md)

- Created eight domain local groups and nested the department global groups into them with [`scripts/12-New-FileShareGroups.ps1`](../scripts/12-New-FileShareGroups.ps1): `DL_FS_Company_RW`, one `DL_FS_<department>_RW` per department and `DL_FS_Finance_RO` for management (**D-043**). The script ran on WKS-001 after a process-only execution policy change (LL-051).
- Built the shares on FS01 with [`scripts/12-New-FileShares.ps1`](../scripts/12-New-FileShares.ps1), run from WKS-001 with `Invoke-Command -FilePath` (**D-048**): File Server role service, `D:\Shares` with inheritance from `D:\` removed, folders for Company and six departments, NTFS permissions that protect each department folder from deletion and renaming (**D-045**), and the shares `\\FS01\Company` and `\\FS01\Departments` with broad share permissions (**D-044**) and Access-Based Enumeration (**D-046**).
- Created `GPO-USR-Drive-Mappings` on the Users OU: `P:` for the company share and `T:` for the department share, targeted by global group membership (**D-047**). Targeting checked from the XML report (LL-054).
- Tested as three standard users from Finance, Sales and Management: tokens, mappings, write access, read-only access to Finance for management, folder protection and no access across departments. ABE hid every refusal (LL-049); a control test with ABE off and a new logon showed the NTFS denial (LL-050, LL-052).
- Open: an extra explicit Administrators entry on the share folders, probably from `CREATOR OWNER` on `D:\` — harmless, to be verified.

## Phase 13 — Restrictive firewall policy on FW01

**Date:** 2026-10-31 · **Commit:** `59199af` · **Evidence:** [phase-13-firewall-policy/validation.md](../evidence/phase-13-firewall-policy/validation.md) · **Incident:** [INC008](../incidents/INC008-gpupdate-computer-policy-hang.md)

- Logged the TEMP-BUILD rules and recorded the real traffic in the Live View before writing any rule; the inventory found ADWS on TCP 9389, missing from the planned list (LL-056).
- Created host, network and port aliases (**D-049**) and built explicit rules on USERS, SERVERS and MGMT, each ending in a logged `BLOCK: <interface> default deny` (**D-050**): AD services, RPC and SMB to their servers only; WinRM and ADWS only from WKS-001 (**D-051**); internet only over TCP 80/443, no QUIC (**D-052**); DNS and NTP to the outside only from DC01 (**D-053**); ICMP only inside the lab (**D-057**); MGMT reaches FW01 only (**D-055**).
- Restricted the web GUI and SSH to MGMT and enabled SSH for root with an ED25519 key and passphrase only (**D-054**).
- Cut over by disabling TEMP-BUILD, testing with new connections, then deleting it (**D-056**, LL-059). Functional tests from WKS-001, DC01 and FS01 passed; negative tests (public DNS, RDP, public NTP, internet ping, GUI and SSH from USERS, MGMT to the servers) were blocked and logged (LL-058, LL-060, LL-061).
- Hit a real fault after the clean-up: `gpupdate` hung on computer policy. The Group Policy log ruled out the firewall; a restart fixed it; root cause not determined (**INC008**, LL-063).
- BACKUP has no rules yet and blocks everything until Phase 16.

## Phase 14 — Delegation, Windows LAPS and closing earlier gaps

**Dates:** 2026-11-25, 2026-12-01, 2026-12-02 · **Commit:** `03a627c` · **Evidence:** [phase-14-delegation-laps/validation.md](../evidence/phase-14-delegation-laps/validation.md) · **Incidents:** [INC012](../incidents/INC012-dhcp-server-not-authorised-at-boot.md), [INC001](../incidents/INC001-locked-account.md)

- A lab start on 2026-11-25 left WKS-001 on APIPA: the DHCP Server on DC01 had checked its authorisation before AD DS was ready and ignored clients for an hour. Investigated through the FW01 filter and relay logs and the DC01 event log, reproduced on 2026-12-01 and fixed by starting the service delayed (**D-058**, **INC012**, LL-064 – LL-070).
- Created `GG_IT_SYSADMINS`, nested in `GG_IT_HELPDESK`, and placed the four `adm-` accounts in their role groups (**D-059**). Delegated password reset, unlock and force change on `OU=Users` and membership of the six department groups to the help desk (**D-060**); set the machine account quota to 0 and delegated computer accounts per OU (**D-061**). All with [`scripts/14-Set-ADDelegation.ps1`](../scripts/14-Set-ADDelegation.ps1); tested positively and negatively as `adm-ewan.campbell`, with the audit trail on DC01 (LL-072, LL-078).
- Extended the schema for Windows LAPS (approved, irreversible), set AD permissions per OU and created `GPO-WKS-LAPS` and `GPO-SRV-LAPS` with [`scripts/14-New-LapsGpos.ps1`](../scripts/14-New-LapsGpos.ps1): passwords backed up to AD, encrypted, decryptable by the help desk for workstations and by systems administration for servers (**D-062**, **D-063**). Role tests and a forced rotation passed; the Domain Admin cannot decrypt (LL-074, LL-075).
- `adm-sophie.clarke` was locked out during the tests; investigated from the DC01 Security log and resolved by the break-glass account (**INC001**, LL-073).
- Closed gaps from Phases 10–13: machine inactivity limit for every account (**D-064**), RemoteSigned on workstations by GPO (**D-065**, LL-076), NetBIOS over TCP/IP disabled (**D-066**), inbound TCP 135 and 7680 blocked on workstations (**D-067**), and the unexplained Administrators entry on the share folders traced to `CREATOR OWNER` and removed (**D-068**, LL-077).
- Open: the share script still creates that entry until it is changed (D-068); the end-to-end test of D-067 needs WKS-002 (Phase 15).

## Phase 15 — Second workstation WKS-002

**Dates:** 2026-12-03, 2026-12-04 · **Commit:** `ec80881` · **Evidence:** [phase-15-wks002/validation.md](../evidence/phase-15-wks002/validation.md) · **Incidents:** [INC005](../incidents/INC005-share-permission-read-only.md), [INC007](../incidents/INC007-wrong-group-membership.md)

- Validated the fixed share script on FS01: `D:\Shares` is protected before its subfolders are created, and no owner entry remains (**D-068 update**, LL-081).
- Built WKS-002 (Windows 11 Enterprise, vTPM, VMware time synchronisation off) with a local `wksadmin`. It took its address, DNS server and disabled NetBIOS from DHCP with no local configuration. Gave it a static MAC and a DHCP reservation, 10.20.10.101 (**D-069**, LL-080).
- Joined WKS-002 with the help desk account `adm-ewan.campbell` under a machine account quota of 0 — the first real use of the Phase 14 delegation. The first attempt failed in a non-elevated window without reaching DC01 (**D-071**, LL-079, LL-085).
- Confirmed that every Phase 14 control reached the new workstation through Group Policy alone: the same six GPOs as WKS-001, the inactivity limit, RemoteSigned, the three Block rules and a LAPS rotation readable by the help desk. Tested workstation to workstation: TCP 135 dropped and logged on WKS-001; 7680 proven by policy only (LL-040).
- Found that the owner of a delegated computer object could grant himself undelegated rights; added `OWNER RIGHTS` with Read Control on both computer OUs (**D-070**, LL-084, LL-086).
- Tested a user in two department groups: one `T:`, Sales (**D-047 update**).
- Documented two simulated incidents: a wrong group membership that exposed Finance and did not end with the group removal (**INC007**, **D-072**, **D-073**, LL-082, LL-083, LL-088), and a share permission set to Read whose author could not be traced (**INC005**, LL-089).

## Phase 16 — BK01 and FS01 backup

**Dates:** 2026-12-05, 2026-12-06, 2026-12-07 · **Commit:** `22c90ee` · **Evidence:** [phase-16-backup/validation.md](../evidence/phase-16-backup/validation.md) · **Incident:** [INC009](../incidents/INC009-deleted-file-recovery.md)

- Added `H_BK01` and the first rules on BACKUP, ending in `BLOCK: BACKUP default deny`, with two exceptions: SMB from FS01 and administration from WKS-001 (**D-074**). Tested from BK01 before the join. Updated FW01 to OPNsense 26.7.10p2.
- Built BK01 (Server 2025 Core, static MAC, VMware time synchronisation off). Its clock was eight hours ahead with nothing able to correct it; set from DC01 before the join (**D-075**, LL-091). Sized down to 2 GB after the host ran out of memory (LL-092).
- Joined BK01 from its own console with `Add-Computer -OUPath` into `OU=Servers` as `adm-sophie.clarke`, instead of pre-staging (**D-041 update**). The OWNER RIGHTS test was first run by mistake as the Administrator; after a clean-up, the owner got *Access is denied* (**D-070 update**). Server GPOs, Windows LAPS and disabled NetBIOS confirmed.
- Created the `E:` backup volume, `svc-backup`, and the `Backup$` and `Status$` shares with one writer each, encrypted (**D-076**). Traced an unexplained owner entry to `CREATOR OWNER` and removed it (LL-090).
- FS01 layer 1: Shadow Copies on `D:` at 19:00 and 20:00 (**D-078**, LL-093). Layer 2: Windows Server Backup of `D:` to BK01 at 21:00 as `svc-backup`, which needed local Backup Operators (**D-079**, **D-080**, LL-094, LL-095). Two scheduled backups ran; the network target keeps one copy only, accepted with Shadow Copies for history (**D-081**).
- Status marker: a SYSTEM task triggered by the successful-backup event writes JSON to BK01 as `FS01$` (**D-077**).
- Restored a deleted Finance folder from Windows Server Backup with content, owner and ACLs identical (**INC009**, LL-102). A new shadow copy was reachable by `@GMT` path only after Previous Versions had listed it (LL-099).
- Wrote [`scripts/16-New-BackupInfrastructure.ps1`](../scripts/16-New-BackupInfrastructure.ps1): idempotent on the existing configuration and corrected five deliberate drifts; the build-from-scratch path has not been run.
- Resolved the WKS-002 clipboard issue (LL-087). Other lessons: LL-096 – LL-098, LL-100, LL-101.
- Open: `svc-backup` logon hardening and the creator entries on computer objects (Phase 18); RPO and RTO note (Phase 17); `Start-WBBackup` from a remote session.

## Phase 17 — DC01 backups, FW01 restore test and recovery objectives

**Dates:** 2026-12-09, 2026-12-10 · **Commit:** `b3b0276` · **Evidence:** [phase-17-backup-recovery/validation.md](../evidence/phase-17-backup-recovery/validation.md) · **Incident:** [INC011](../incidents/INC011-kerberos-time-skew.md)

- Found that FS01's missed 21:00 backup had caught up at start-up before BK01 was running and failed; no status marker was written. Changed the start order to BK01 before FS01 and validated the catch-up (**D-083**, LL-103).
- Added the SERVERS rule DC01 → BK01 TCP 445, tested before and after with a negative test on 5985, and created `DCBackup$` on BK01 for `DC01$` only, encrypted (**D-082**). A WinRM session on DC01 reaches the share through a forwarded TGT; member servers have no delegation (LL-104).
- Installed Windows Server Backup on DC01 and ran the first System State backup to BK01 from a SYSTEM task: about 28 minutes, 10.1 GB, AD, Registry and SYSVOL, written as `DC01$`. BK01 now holds the AD database and is a Tier 0 asset (**D-082**).
- Exported DHCP and backed up all 11 GPOs, both checked against the live server; restored one GPO into an unlinked test GPO with identical settings, then removed it.
- Replaced the first System State task with one daily script and task: GPO and DHCP every run, System State when seven days old, seven versions kept, copied to BK01 (**D-084**, [`scripts/17-Start-DC01Backup.ps1`](../scripts/17-Start-DC01Backup.ps1)). Tested without and with System State; the network target keeps one System State copy, as for FS01. Fixed the trigger offset and a log filter that dropped `wbadmin` lines (LL-107).
- Exported the FW01 configuration encrypted to the host, outside the repository, and tested a full restore twice: a test alias created after the export disappeared and all connectivity tests matched the baseline. Traffic outage measured at 22 s (LL-105). Delivers the restore test planned in D-003.
- Simulated a 30-minute clock skew on WKS-002: the user was not affected, while DC01 logged Kerberos `0x25` failures; fixed by starting the Time service (**INC011**, LL-106).
- Checked the AD recovery settings: Recycle Bin disabled; all OUs under `OU=PAKNAOO` protected, the built-in `OU=Domain Controllers` not.
- Recorded the recovery objectives the lab achieves, measured, estimated or untested ([architecture](architecture.md#recovery-objectives)).
- Open: the first automatic weekly System State (from 2026-12-17) and its log; logging on the new SERVERS rule to be aligned with the FS01 rule. Moved to Phase 18: the AD Recycle Bin decision, protection of `OU=Domain Controllers`, BK01 as a Tier 0 asset, `svc-backup` logon hardening, audit verification with the Kerberos events of this phase. Phase 20: the old FW01 snapshot.

## Phase 18 — Audit verification and hardening

**Date(s):** 2026-12-12 · **Commit:** `2172843` · **Evidence:** [phase-18-audit-hardening/validation.md](../evidence/phase-18-audit-hardening/validation.md) · **Incident(s):** none

- Took a read-only inventory of the audit policy, GPOs, logon rights, `svc-backup` logon history and computer object ACLs on DC01, FS01 and BK01: 17 identical audit subcategories from GPO-Audit-Policy at the domain root, no File Share auditing, no Deny logon rights in any GPO.
- Tested what the audit trail records: account and group changes were logged, but creating or deleting an OU left no trace. Added an audit entry on `OU=PAKNAOO` and proved it with the same test before and after (**D-086**, LL-108).
- Enabled File Share auditing on FS01 only, through a filtered GPO; a test share change now records who changed it and the old and new permissions (**D-087**, LL-109, LL-111). Closes the audit gap of INC005.
- Denied local and RDP logon to `svc-backup` on every domain machine; batch and network logon untouched; the 21:00 backup ran as before (**D-088**). Closes the open risk of D-080.
- Moved BK01 to a new protected OU, `Tier0Servers`, with its own LAPS policy whose only decryptor is an empty group, `GG_T0_ADMINS`; owner set to Domain Admins (**D-089**). The break-glass read worked, but WKS-001 kept decrypting after leaving the group, even after a reboot (LL-110).
- Enabled the AD Recycle Bin and tested a restore of a deleted group with its membership; the restore is audited as 5138 (**D-090**). Protected `OU=Domain Controllers` (**D-085**).
- Enabled logging on the FS01 → BK01 rule, so both SMB rules to BK01 log (**D-091**); disabled sleep on WKS-001 (**D-092**, LL-112).
- Checked the computer object ACLs: no creator entries on BK01 and WKS-002, which were cleaned with `dsacls /R` in Phases 15–16; no clean-up needed (**D-070 update**).
- Verified Kerberos auditing with a user logon after two wrong passwords; checked the DC01-Backup and FS01 catch-ups after start-up and the regular 21:00 and 21:30 runs.
- Added [`scripts/18-Set-AuditAndTier0.ps1`](../scripts/18-Set-AuditAndTier0.ps1) for D-085 – D-090, tested on the existing state, after deliberate drift and on a repeat run.
- Open: the first automatic weekly System State and its log; daily volume of D-086 events; whether LL-110 persists; the DC01-Backup catch-up margin (BK01 up for 23 s); creator entries on the next computer object created by a delegated role; optionally, an FS01 catch-up with D-088 in place.

## Phase 19 — Incidents INC003, INC004, INC006, INC010

**Date(s):** 2026-12-15, 2026-12-18 · **Commit:** `e60ceb2` · **Evidence:** [phase-19-incidents/validation.md](../evidence/phase-19-incidents/validation.md) · **Incident(s):** [INC003](../incidents/INC003-dns-server-wrong-dhcp-option.md), [INC004](../incidents/INC004-department-drive-folder-renamed.md), [INC006](../incidents/INC006-gpo-not-applied-computer-read.md), [INC010](../incidents/INC010-winrm-access-denied-sysadmins.md)

- Simulated a wrong DNS server on WKS-002's DHCP reservation: drives disconnected and user policy failed with a message about connectivity to a domain controller, while TCP to the DC worked; traced through FW01 Live View to the reservation option and fixed (**INC003**, LL-113, LL-114, LL-115).
- Simulated a renamed department folder: `T:` reported `OK` but did not open; access-based enumeration showed the new name; who renamed it cannot be determined without File System auditing (**INC004**).
- Simulated a user GPO scoped to a group by removing Authenticated Users: every tool reported success and `gpresult` gave *Unknown Reason*; a cause test with Domain Computers Read proved the MS16-072 requirement; permissions restored (**INC006**, LL-116).
- Found that systems administrators could not use WinRM on FS01 with their named accounts; added them to the local Administrators of member servers in `OU=Servers` through Restricted Groups, Tier 0 out of scope, with [`scripts/19-Set-ServerAdminsGpo.ps1`](../scripts/19-Set-ServerAdminsGpo.ps1) (**INC010**, **D-093**).
- Closed the checks carried over from Phase 18: the first automatic System State, validated in the catalogue rather than the log (**D-084 update**, LL-117); the DC01-Backup catch-up margin, recorded as a known limitation; the daily volume of D-086 events (none in a normal session); the FS01 catch-up with D-088 in place.
- Open: LL-110 (WKS-001 still decrypts BK01's LAPS password); creator entries on the next computer created by a delegated role (D-070); a retry of the copy to BK01 in `Start-DC01Backup.ps1` (identified, not implemented); WKS-001 licence rearm due 9–16 January 2027.

## Phase 20 — Closure

**Date(s):** 2026-12-18 · **Commit:** _to be added_ · **Evidence:** [phase-20-closure/validation.md](../evidence/phase-20-closure/validation.md) · **Incident(s):** none

- Deleted the last VMware snapshot of FW01, left from after its installation.
- Removed every reference to planned follow-up work, so that the repository describes a finished project; design rationale that depended on it is kept in neutral terms, and results, dates and evidence are unchanged.
- Audited the whole repository before it is public: all text for host data and secrets, the tracked file types against the rules, and every screenshot with OCR. One host path on a Phase 10 screenshot was found and masked (LL-118). Domain SIDs of the test domain are kept, with a note.
- Rewrote the README as the final project page: skills shown, environment with a diagram, featured case studies (backup and recovery, INC012, INC010, INC003), all incidents, security design, known limitations, how to read the repository.
- Closed with these items documented as known limitations, not pursued: LL-110, creator entries on delegated computer objects (D-070 update), a retry of the copy to BK01 (D-084 update).
