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

## D-007 - Temporary TEMP-BUILD firewall rules during the build

**Context:** OPNsense blocks all traffic on a new interface until rules are added. DC01, FS01 and the workstations need outbound access (internet via NAT, DNS through Unbound, inter-segment traffic) while they are built, but the restrictive alias-based policy is only designed in Phase 13, once the required AD and SMB flows are known.

**Decision:** USERS and SERVERS each get one permissive rule - Pass, in, IPv4, source = the segment's own network, any protocol, any destination - with logging enabled. Both rules are described with the prefix `TEMP-BUILD:`. BACKUP has no rules (default block) until Phase 16. MGMT keeps the default LAN allow rule until Phase 13.

**Alternatives considered:** Writing the final restrictive policy now - rejected: the flows it must allow do not exist yet, so the rules would be guessed and repeatedly loosened during the build. Allow-any rules without a source restriction - rejected: a rule limited to the segment's own network does not pass traffic with source addresses from other networks.

**Consequences:** The build can proceed without firewall troubleshooting in every phase. The `TEMP-BUILD:` prefix makes the rules easy to find and remove in Phase 13, where an alias-based policy replaces them. Logging from the start provides a before-and-after record of the traffic the final policy must allow.

## D-008 - Phase 03 end-to-end validation deferred to Phases 04 and 09

**Context:** At Phase 03 no end hosts exist in USERS or SERVERS. A ping from FW01 to its own interface addresses proves only that the interfaces are up, not that traffic is forwarded between segments.

**Decision:** Phase 03 validates the configuration (routing table, rules, source NAT, Unbound access). Forwarding tests are recorded as open checks in the Phase 03 validation and closed from DC01 in Phase 04 (SERVERS → gateway, internet, DNS) and from WKS-001 in Phase 09 (USERS ↔ SERVERS).

**Alternatives considered:** Temporary Alpine Linux live VMs as test probes - rejected: an extra component outside the scope of a Windows lab. Merging Phases 03 and 04 - rejected: it mixes the network layer and the server build in one phase and makes faults harder to isolate.

**Consequences:** Phase 03 is closed with explicitly open checks rather than an unverified PASS. The open checks are tracked in the Phase 03 validation file and updated with evidence when Phases 04 and 09 are completed.

## D-009 - VMware Tools Typical install, host time synchronisation disabled

**Context:** DC01 will be the time source for the domain and must synchronise with external NTP (Phase 06). VMware Tools can set the guest clock from the host and offers Typical and Complete installs.

**Decision:** VMware Tools is installed with the Typical option. Periodic time synchronisation with the host is disabled in the VM options from the first boot. Disabling synchronisation on events such as resume and snapshot restore follows in Phase 06.

**Alternatives considered:** Complete install - rejected: it adds optional components a domain controller does not need, and every extra component widens the attack surface. Host time synchronisation - rejected: the guest clock would follow the host instead of the NTP hierarchy, and two competing time sources on a DC lead to clock jumps and Kerberos failures.

**Consequences:** DC01 keeps one time authority, configured explicitly in Phase 06. Until then it uses the Windows default time source.

## D-010 - Apply Windows updates before promotion to domain controller

**Context:** A fresh Windows Server 2025 installation is several cumulative updates behind. DC01 is promoted to a domain controller in Phase 05.

**Decision:** All available updates are installed through sconfig before AD DS is installed.

**Alternatives considered:** Promote first and patch later - rejected: AD DS would run on an unpatched system, and the long first round of updates and restarts would fall on a live domain controller.

**Consequences:** Promotion starts from a patched baseline. The first update round on 2 GB RAM took over an hour (LL-009). Ongoing updates are managed through Group Policy from Phase 10.

## D-011 - DC01 forwards external queries to Unbound only; root hints disabled

**Context:** DC01 resolves the domain zones itself and must send all other queries upstream. Promotion set the previous DNS server, Unbound on FW01 (10.20.20.254), as a forwarder but left root hints enabled (LL-015).

**Decision:** DC01 uses 10.20.20.254 as its only forwarder, with `UseRootHint` set to False.

**Alternatives considered:** Keeping root hints as a fallback - rejected: if Unbound stopped answering, DC01 would silently start resolving from the root servers itself, bypassing the lab's resolver. Once the restrictive firewall policy is in place (Phase 13), those queries would be blocked, producing intermittent and misleading DNS failures.

**Consequences:** All external DNS leaves the lab through one resolver, which keeps resolution predictable and gives one point to log and control in Phase 13. If Unbound is down, external resolution fails cleanly, and that is the expected symptom during DNS troubleshooting (INC003).

## D-012 - Reverse lookup zones for all four segments from the start

**Context:** PTR records are needed for servers now, for DHCP clients in USERS (Phase 08) and for PRTG01 and WAZUH01 on MGMT (repositories 2 and 3).

**Decision:** AD-integrated reverse zones are created for 10.20.10.0/24, 10.20.20.0/24, 10.20.30.0/24 and 10.20.40.0/24, replicated forest-wide.

**Alternatives considered:** Creating each zone when its first host appears - rejected: hosts joining before their zone exists do not register PTR records, and the gap only shows later as failed reverse lookups in logs and monitoring.

**Consequences:** Every host registers both A and PTR records from its first boot in the domain. Reverse lookups in logs, `tracert` and monitoring return names instead of bare addresses.

## D-013 - DC01 DNS client: own address first, loopback second

**Context:** After promotion DC01 is both a DNS server and a DNS client of itself.

**Decision:** The DNS client order on DC01 is 10.20.20.10 followed by 127.0.0.1.

**Alternatives considered:** Loopback only, or loopback first - rejected: Microsoft guidance for domain controllers is to list loopback last, not first. FW01 as a DNS server - rejected: Unbound does not hold the AD zones, so DC locator and registration would fail.

**Consequences:** DC01 resolves the domain zones from its own DNS service and registers its records there. When a second DC exists, its address goes into the list ahead of loopback.

## D-004 amendment (Phase 05) - IPv6 stays enabled in Windows on DC01

**Context:** D-004 makes the lab IPv4-only. Microsoft does not support disabling IPv6 on domain controllers.

**Decision:** IPv6 remains enabled in Windows on DC01. IPv4-only applies at the network level: FW01 has no IPv6 addressing or routing.

**Consequences:** DC01 registers an AAAA record with its link-local address. This record is expected and is not a sign of IPv6 connectivity.

## D-014 - The PDC emulator syncs from pool.ntp.org; all other machines follow the domain hierarchy

**Context:** Kerberos tolerates at most five minutes of clock skew by default, so the domain needs one trusted time source. Before this phase DC01 served its own hardware clock (LL-017).

**Decision:** DC01, as PDC emulator, synchronises from `0.pool.ntp.org`, `1.pool.ntp.org` and `2.pool.ntp.org` in client mode (`0x8`) and is marked as a reliable time source (`/reliable:yes`). All other domain members keep the default domain hierarchy (`NT5DS`) and take their time from DC01.

**Alternatives considered:** FW01 as an internal NTP server for the domain - rejected: the AD time hierarchy starts at the PDC emulator anyway, so this would add a dependency on a firewall service without removing any. A single external peer - rejected: three peers give redundancy and let w32time discard a bad source.

**Consequences:** One time authority for the domain, with an external reference. In Phase 13 outbound NTP to the internet is restricted to DC01 only.

## D-015 - VMware time synchronisation fully disabled in the .vmx file

**Context:** The *Synchronize guest time with host* option disabled in Phase 04 (D-009) only stops periodic synchronisation. VMware Tools still corrects the guest clock on events such as Tools start-up, resume, snapshot restore and disk shrink.

**Decision:** With DC01 powered off, the seven `time.synchronize.*` entries (`continue`, `restore`, `resume.disk`, `shrink`, `tools.startup`, `tools.enable`, `resume.host`) are set to `"FALSE"` in `DC01.vmx`, alongside `tools.syncTime = "FALSE"`.

**Alternatives considered:** Relying on the GUI checkbox alone - rejected: the clock would still be stepped by VMware Tools outside w32time's control.

**Consequences:** DC01's clock is set only by w32time. The Kerberos time-skew incident (INC011) can be simulated reliably, because VMware will not silently correct the clock on the administrator's behalf.

## D-016 - Temporary DC01 snapshot until the first domain join

**Context:** DC01 is not restored from snapshots after promotion (see Architecture → DC01 → Recovery). That rule exists because of two mechanisms: computer account passwords of domain members diverge from what the restored DC holds, and with more than one DC a restore causes USN rollback. Until Phase 09 the domain has no members and only one DC, so neither mechanism applies; a restore would only lose the changes made after the snapshot.

**Decision:** The two earlier DC01 snapshots, including `DC01-phase04-pre-promotion`, were consolidated into the base disk. One new snapshot, `DC01-phase06-temp-pre-join`, was taken with the VM powered off (no memory state) and described as *Temporary safety net. DELETE before first domain join (phase 9)*.

**Alternatives considered:** No snapshot after promotion - rejected for this window only: Phases 06–08 change DNS, time, OUs and DHCP on a DC with no dependants, and a clean rollback point costs nothing until a member exists. Keeping the snapshot after Phase 09 - rejected: from then on a restore would break members' secure channels.

**Consequences:** The snapshot must be deleted before WKS-001 joins the domain; this is tracked as an open item. After that, DC01 is protected only by System State backup (Phase 17). The `vm.genid` entry in `DC01.vmx` shows that the VM exposes a VM-Generation ID, which Windows Server domain controllers use to detect a snapshot restore and apply safeguards against USN rollback; it does not prevent lost changes or computer password divergence.

## D-017 - A single top-level OU, PAKNAOO, for all company objects

**Context:** A new domain places users in `CN=Users` and computers in `CN=Computers`. These are containers, not OUs: Group Policy cannot be linked to them, and `CN=Users` also holds built-in accounts and groups.

**Decision:** All company objects live under one top-level OU, `OU=PAKNAOO`, with child OUs for Users (one per department), Admin Accounts, Computers (Workstations, Servers), Groups (Security, Distribution), Service Accounts and Disabled Objects. All OUs are protected from accidental deletion.

**Alternatives considered:** OUs named `Users` and `Computers` directly under the domain root - rejected: easily confused with the default containers of the same names. Leaving objects in the default containers - rejected: no GPO targeting and no clean delegation boundary.

**Consequences:** Company-wide GPOs and delegation can be applied once at `OU=PAKNAOO`, and more specific ones at child OUs. Built-in objects stay separate from company objects.

## D-018 - New computers are created in the Workstations OU (redircmp)

**Context:** Computers that join the domain are created in `CN=Computers` by default, where no GPO applies.

**Decision:** The default computer location is redirected with `redircmp` to `OU=Workstations,OU=Computers,OU=PAKNAOO`. Servers are moved to `OU=Servers` when they join (Phase 11).

**Alternatives considered:** Moving each computer after it joins - rejected: until it is moved, a new workstation runs without the workstation baseline and firewall policies.

**Consequences:** A workstation receives the workstation GPOs (Phase 10) from its first boot in the domain. Server joins need one explicit step, which is part of the server build procedure.

## D-019 - Separate adm- accounts with no standing privileges

**Context:** IT staff need administrative rights, but everyday work such as e-mail and browsing exposes the credentials in use.

**Decision:** Each IT user has a standard account and a separate `adm-firstname.lastname` account in `OU=Admin Accounts`. The `adm-` accounts are members of no privileged group. Their rights come from delegation in Phase 14; no one is a standing member of Domain Admins. Until then, build work uses the break-glass `PAKNAOO\Administrator`.

**Alternatives considered:** Adding IT users to Domain Admins - rejected: a stolen everyday credential would give control of the domain. A single shared admin account - rejected: actions could not be traced to a person.

**Consequences:** Admin actions are attributable and limited to what is delegated. Credential theft from a standard account does not give administrative access.

## D-020 - AD objects created by an idempotent script, with passwords entered at run time

**Context:** The OU tree, groups and 30 accounts must be reproducible and reviewable, and the repository must contain no secrets.

**Decision:** [`scripts/07-New-ADStructure.ps1`](../scripts/07-New-ADStructure.ps1) creates the structure. It skips objects that already exist and changes nothing it did not create, checks the 20-character `sAMAccountName` limit, and asks for two initial passwords (one for standard accounts, one for `adm-` accounts) through `Read-Host -AsSecureString`. All accounts must change their password at first logon. The initial passwords are chosen to meet the 14-character policy that Phase 10 introduces.

**Alternatives considered:** Creating objects by hand - rejected: not reproducible and error-prone for 30 accounts. Passwords in the script or a CSV file - rejected: they would end up in the repository.

**Consequences:** The AD structure is documented as code and safe to re-run. Passwords never appear in a file, transcript or console history.

## D-021 - Domain local groups are created with the resources they protect

**Context:** Access follows AGDLP: accounts → global groups → domain local groups → permissions.

**Decision:** Phase 07 creates only the global groups (`GG_*`). The domain local groups (`DL_FS_*_RW` and similar) are created in Phase 12, together with the SMB shares and NTFS permissions they grant access to.

**Alternatives considered:** Creating all groups now - rejected: domain local groups describe specific resources, which do not exist yet.

**Consequences:** Every domain local group is created with a resource and a permission attached, so none sit unused.

## D-022 - DHCP on DC01, reaching USERS through the OPNsense relay

**Context:** Clients in USERS and the DHCP server on DC01 are in different layer 3 segments. DHCP discovery is a broadcast and does not cross a router.

**Decision:** DHCP runs on DC01. FW01 runs a DHCP relay on its USERS interface that forwards client broadcasts to 10.20.20.10 as unicast. FW01 itself serves no DHCP (D-006).

**Alternatives considered:** DHCP on FW01 - rejected: the lab is built to practise Windows DHCP and relay troubleshooting (INC002), and it keeps DHCP, DNS registration and AD on one platform. A DHCP server in USERS - rejected: an extra server for a single segment.

**Consequences:** One DHCP server serves any number of segments through relays. The relay is a dependency: if it stops, clients fall back to APIPA addresses (INC002). The restrictive policy in Phase 13 must allow DHCP (UDP 67) between FW01 and DC01. FW01's own outbound traffic is allowed by default, but DC01's replies are addressed to the relay address in USERS and currently pass only because of the TEMP-BUILD rule on SERVERS.

## D-023 - Dedicated svc-dhcp-dns account for DHCP DNS updates

**Context:** When DHCP runs on a domain controller and no credentials are set, it registers client DNS records as the DC's computer account. The records are then owned by a domain controller, and Microsoft recommends configuring dedicated credentials in this case.

**Decision:** The DHCP server registers records with `PAKNAOO\svc-dhcp-dns`, a standard user in Service Accounts with no group memberships, *password never expires* and *user cannot change password*. Its password was entered through `Read-Host -AsSecureString` and does not appear in any evidence. The forward zone and the USERS reverse zone accept secure dynamic updates only.

**Alternatives considered:** No credentials (the DC's computer account) - rejected for the reason above. A group managed service account - rejected: the DHCP server's DNS credential setting takes a user name and password, not a gMSA.

**Consequences:** DHCP-registered records have a low-privilege owner. The password does not rotate on its own, so changing it is a manual task, done in `Set-DhcpServerDnsCredential` at the same time as on the account.

## D-024 - USERS scope .100–.199 with an 8-day lease

**Context:** USERS holds desktop workstations. Some addresses must stay free for static assignments and reservations.

**Decision:** The scope hands out 10.20.10.100–10.20.10.199 with an 8-day lease, the Windows Server default. 10.20.10.1–.99 are kept for static addresses and reservations; .254 is the gateway.

**Alternatives considered:** A full-range scope with exclusions - rejected: a fixed range is easier to read in logs and incident work. A short lease - rejected: desktops in an office rarely move, and short leases only add renewal traffic.

**Consequences:** 100 addresses for clients, well above the lab's needs. An address outside .100–.199 in USERS is immediately recognisable as static or wrong.

## D-025 - Domain clients use only DC01 for DNS

**Context:** Domain members must find domain controllers through SRV records in the AD-integrated zones.

**Decision:** DHCP option 6 gives clients 10.20.20.10 only. FW01's Unbound is not offered to clients.

**Alternatives considered:** Unbound on FW01 as a secondary DNS server - rejected: Unbound does not hold the AD zones, so a client that switched to it would stop finding the domain controller, causing intermittent logon and Group Policy failures.

**Consequences:** All client lookups go through DC01, which forwards external names to Unbound (D-011). With a single DC there is no DNS redundancy; a second DC would be added to option 6.

## D-016 update (Phase 09) - Temporary DC01 snapshot deleted before the first join

**Context:** D-016 allowed one temporary DC01 snapshot only until a computer joined the domain.

**Decision:** `DC01-phase06-temp-pre-join` was deleted before WKS-001 joined. Snapshot Manager is empty and `DC01.vmx` points at the base disk `DC01.vmdk`.

**Consequences:** From the first join onwards, DC01 is protected only by System State backup (Phase 17).

## D-026 - Permanent DHCP rule on USERS (UDP 68 → 67, any source)

**Context:** The USERS pass rules allow only sources in USERS net, so that spoofed sources are dropped (D-007). A client without an address sends DHCP requests from 0.0.0.0, which that rule does not match; this blocked the first client (INC002).

**Decision:** A rule on USERS, above the TEMP-BUILD rule, passes IPv4 UDP from any source port 68 to any destination port 67, with logging. It is the only exception to the source restriction on USERS and is not temporary: it stays in the Phase 13 policy.

**Alternatives considered:** Removing the source restriction from USERS rules - rejected: it would admit spoofed traffic for every protocol to fix one. Static addresses for clients - rejected: it defeats the purpose of DHCP and the relay (D-022).

**Consequences:** Clients without an address can reach the relay; the exception covers DHCP ports only and every match is logged. Lease renewals are sent by unicast from the client's own address directly to 10.20.20.10:67; the Phase 13 policy must allow that flow as well.

## D-027 - vTPM with partial VM encryption for Windows 11

**Context:** Windows 11 requires TPM 2.0. In VMware Workstation a virtual TPM requires the VM to be encrypted.

**Decision:** WKS-001 has a vTPM with *partial* encryption (`encryptionType = "partial"`): only the files the TPM needs are encrypted, not the whole VM. The encryption password is stored offline.

**Alternatives considered:** Full VM encryption - rejected: a performance cost on every disk operation, with no benefit in a lab. Bypassing the Windows 11 TPM check - rejected: an unsupported configuration that would not represent a real company workstation.

**Consequences:** WKS-001 meets the Windows 11 requirements with minimal overhead. `WKS-001.vmx` contains key material (`encryption.keySafe`, `encryption.data`, vTPM certificates) and is never added to the evidence.

## D-028 - Local wksadmin account instead of the built-in Administrator or a Microsoft account

**Context:** Windows 11 setup steers towards a Microsoft account. A company workstation needs a local administrator for recovery when the domain is unavailable.

**Decision:** During setup a local account, `wksadmin`, was created through *Domain join instead*. No Microsoft account is linked, and all privacy options were turned off.

**Alternatives considered:** A Microsoft account - rejected: a company device must not be tied to a personal cloud identity. The built-in Administrator - rejected: a well-known account name is the first target of password guessing.

**Consequences:** Each workstation has one local administrator with a non-default name. Its password will be managed by Windows LAPS from Phase 14.

## D-029 - Domain join with the break-glass account during the build

**Context:** Joining a computer requires rights to create a computer account in AD. Delegation is set up in Phase 14.

**Decision:** WKS-001 was joined with `PAKNAOO\Administrator`, entered through `Get-Credential`. `ms-DS-MachineAccountQuota` is left at its default of 10 for now.

**Alternatives considered:** Delegating join rights now - rejected: delegation is designed as one piece of work in Phase 14, together with the help desk rights.

**Consequences:** The default quota lets any domain user join up to 10 computers. Phase 14 restricts the quota and delegates join rights explicitly.

## D-030 - WKS-001 as the only evidence collection point; Shared Folder for exchange only

**Context:** Evidence comes from several VMs, and the plan forbids repository content or GitHub credentials inside the lab. Shared folders on servers would open a channel between the host and production-like systems.

**Decision:** All evidence is gathered on WKS-001 in `C:\Evidence`. Server transcripts are pulled over WinRM with `Copy-Item -FromSession`, not through shares on the servers. A VMware Shared Folder exists on WKS-001 only, in the *Enabled until next power off or suspend* mode, pointing at a host folder outside the repository (`D:\LabExchange\winops`) and not mapped as a network drive. Files move host-side from that folder into `evidence-raw/`, and only selected material into `evidence/`.

**Alternatives considered:** Shared Folders on every VM - rejected: an open host–VM channel on servers. Mounting the repository in a VM - rejected: lab systems would have write access to the repository.

**Consequences:** One path for evidence, easy to audit. The share disappears when WKS-001 powers off, so in repository 3 no host channel is left open while attacks are simulated.

## D-031 - GPOs created and linked with PowerShell; security settings edited in GPMC

**Context:** The plan uses RSAT on WKS-001 for viewing only and makes changes with PowerShell. The GroupPolicy module can only set registry-based policies (`Set-GPRegistryValue`); password, audit, firewall and security option settings are not available to it.

**Decision:** GPOs are created and linked with `New-GPO` and `New-GPLink`. Settings that the module cannot write are edited in the Group Policy Management Editor. This is a deliberate exception to the PowerShell-only rule. The configuration is evidenced by `Get-GPOReport` and `Backup-GPO`, not by the editing method.

**Alternatives considered:** Editing `GptTmpl.inf` and `audit.csv` in SYSVOL directly - rejected: unsupported and error-prone, and it bypasses GPO version handling. Third-party modules - rejected: an extra dependency for a handful of settings.

**Consequences:** Every GPO is reproducible from its backup and documented by its report. Settings made in the editor must be checked in the report, because an edit is not evidence that a setting was saved (LL-031).

## D-032 - Password policy following NCSC guidance: no periodic expiry

**Context:** The original plan set a 90-day expiry. Current NCSC guidance advises against forced regular password changes.

**Decision:** The Default Domain Policy sets a minimum length of 14, complexity on, no maximum age, a minimum age of 1 day and a history of 24. Accounts lock for 15 minutes after 5 failed attempts; the counter resets after 15 minutes. *Allow administrator account lockout* is enabled. The settings are edited only in the Default Domain Policy.

**Alternatives considered:** 90-day expiry - rejected: forced changes lead to predictable patterns (`Spring2026!` → `Summer2026!`) and add help desk load without real protection. `Set-ADDefaultDomainPasswordPolicy` - rejected: the domain password policy is applied from the Default Domain Policy, so changes made directly on the domain object are overwritten at the next policy refresh.

**Consequences:** Protection comes from length, lockout and audit. Passwords are changed when compromise is suspected, not on a timer. The built-in Administrator, used as the break-glass account, is not exempt from lockout. The lockout events feed INC001.

## D-033 - Advanced audit linked at the domain root, before any incident work

**Context:** The incidents in Phase 19 and repository 3 need logon, account and process evidence. Without auditing, events such as 4720 and 4740 are never written.

**Decision:** GPO-Audit-Policy is linked at the domain root, so domain controllers and members get one configuration. It enables *Force audit policy subcategory settings* and the subcategories listed in the Phase 10 validation, command lines in event 4688, PowerShell Script Block Logging (4104) and a 256 MB Security log. Process Creation and Directory Service Changes audit both success and failure, which goes beyond the original plan.

**Alternatives considered:** Legacy category-level audit - rejected: too coarse, and it conflicts with subcategory settings. Separate audit GPOs for servers and workstations - rejected for now: one policy is simpler to verify, and the volume is manageable in the lab.

**Consequences:** Account lifecycle, logon failures, process command lines and PowerShell content are recorded from now on, before any fault is introduced. With process auditing the default 20 MB Security log is not enough: WKS-001's log was already full at that size and grew past it immediately after the change.

## D-034 - Workstation baseline of ten chosen settings, with Windows Update in the same GPO

**Context:** Workstations need hardening, and the plan had no update policy without WSUS.

**Decision:** GPO-WKS-Security-Baseline holds ten settings, each with its own reason: LLMNR off, NetBIOS name resolution off, NTLMv2 only, SMB client signing required, last signed-in user hidden, UAC on the secure desktop, Defender real-time protection that cannot be turned off and PUA blocking, no write access to removable disks, AutoPlay off on all drives, and Windows Update with automatic download, scheduled install, active hours 08:00–23:00 and deadlines (quality 3 days, feature 7 days, grace 2 days).

**Alternatives considered:** Importing the Microsoft Security Baseline - rejected for this lab: several hundred settings that could not each be explained or tested. WSUS - rejected: an extra server for a lab with two workstations.

**Consequences:** Each setting can be explained and is validated by its effective value. The baseline grows only by adding a setting with a reason. Turning NetBIOS name resolution off also addresses the NetBIOS traffic seen in the FW01 log in Phases 04 and 06.

## D-035 - WinRM restricted by a Block rule for every address except the admin workstation

**Context:** Server Core is managed only through PowerShell Remoting, and only WKS-001 should be able to do that. The built-in local rule *Windows Remote Management (HTTP-In)* allows connections from any address, and firewall rules from a GPO are added to local rules, not substituted for them.

**Decision:** GPO-SRV-WinRM-Restriction holds one inbound rule, `SRV-WinRM-Block-Except-WKS001`: Block TCP 5985 and 5986 from `0.0.0.0-10.20.10.99` and `10.20.10.101-255.255.255.255`, on all profiles. In Windows Firewall a Block rule takes precedence over an Allow rule. WKS-001 keeps 10.20.10.100 through a DHCP reservation. The GPO was linked first to the Servers OU, checked in its report and only then linked to the Domain Controllers OU, with a recovery plan ready (disable the link in GPMC and run `gpupdate` from the DC01 console). Port 5986 is included although no HTTPS listener exists.

**Alternatives considered:** An Allow rule for 10.20.10.100 - rejected: it would sit next to the built-in Allow-any rule and restrict nothing. Disabling the built-in rule through the GPO - rejected: it changes Windows' own rules and is easy to undo by mistake.

**Consequences:** Only WKS-001 can open a remote session to servers and the DC. The restriction depends on WKS-001's address: if the reservation is lost, remote management stops and recovery is from the VM console. Other firewall settings in this GPO are *Not Configured*, so the DC's own role rules (DNS, LDAP, Kerberos, DHCP) are untouched. FS01 and BK01 get the rule when they join the Servers OU. OPNsense adds the same restriction at the network layer in Phase 13.

## D-036 - Workstation firewall enforced by GPO, local rules kept

**Context:** Workstation firewall state and logging should not depend on local settings.

**Decision:** GPO-WKS-Firewall sets the Domain, Private and Public profiles to on, inbound Block and outbound Allow, with logging of dropped packets (16384 KB). *Apply local firewall rules* stays Yes. One rule, `WKS-ICMP-Echo-In-Lab`, allows ICMPv4 echo requests from 10.20.0.0/16.

**Alternatives considered:** *Apply local firewall rules: No* - rejected: every Windows rule the workstation needs would have to be rebuilt in the GPO. ICMP from any source - rejected: diagnostics and monitoring only need the lab range.

**Consequences:** Profiles and default actions are controlled centrally, while Windows' own rules keep working. Ping from the lab supports diagnostics now and monitoring in repository 2. The drop log does not yet work on WKS-001 (open issue in the Phase 10 validation).

## D-037 - Screen lock as a user policy on the Users OU

**Context:** An unattended, unlocked session is an easy way in. Cyber Essentials requires devices to be locked with a password or PIN.

**Decision:** GPO-USR-Screen-Lock, linked to `OU=Users`, enables the screen saver `scrnsave.scr` after 600 seconds, protects it with a password and prevents users from changing it.

**Alternatives considered:** A computer setting (*Interactive logon: machine inactivity limit*) - rejected for now: the plan targets user sessions, and a user policy shows clearly in `gpresult` per user. A shorter timeout - rejected: 10 minutes is a common office baseline.

**Consequences:** All staff accounts get the lock. Accounts outside `OU=Users` — the `adm-` accounts and the built-in Administrator — are not covered; this gap is addressed with delegation in Phase 14.

## D-038 - No permanent host route to the lab segments

**Context:** D-001 limits the host to the MGMT segment. The negative WinRM test needed a source other than WKS-001.

**Decision:** For the test only, a route to 10.20.20.0/24 via 10.20.40.254 was added to the host's active store (`New-NetRoute -PolicyStore ActiveStore`) and removed straight after.

**Alternatives considered:** A persistent host route - rejected: it would give the host permanent access to SERVERS and weaken D-001. Testing from a second lab VM - rejected: WKS-002 does not exist yet.

**Consequences:** Outside tests the host reaches only MGMT. The route does not survive a restart even if removing it is forgotten.

## D-036 update (2026-10-29) - Local rules kept: consequences found in testing

**Context:** D-036 kept *Apply local firewall rules: Yes*. Testing from DC01 after the firewall fixes showed what that admits.

**Finding:** Built-in local rules accept TCP 135 (*Remote Assistance (DCOM-In)*, Domain profile, any address) and TCP/UDP 7680 (*Delivery Optimization*, all profiles, any address) on WKS-001 from anywhere in the lab, regardless of the GPO.

**Decision:** No change in Phase 10. In Phase 13/14 these rules are disabled or restricted by GPO (or Delivery Optimization is set to HTTP only), and the OPNsense policy becomes the second layer for USERS ↔ USERS and SERVERS → USERS traffic.

**Consequences:** Until then, the RPC endpoint mapper on workstations is reachable from the whole lab. This is part of the attack surface described in repository 3.

## D-039 - Firewall configured only through Windows Defender Firewall with Advanced Security

**Context:** GPO-WKS-Firewall had firewall settings in two places: Advanced Security and the legacy Administrative Templates (*Network → Network Connections → Windows Defender Firewall*). Both write to the same values under `HKLM\SOFTWARE\Policies\Microsoft\WindowsFirewall`. The Domain profile's state and logging existed only in the legacy template, which made the effective configuration impossible to read from one place and led to the empty-log investigation in Phase 10.

**Decision:** Firewall settings are made only in Windows Defender Firewall with Advanced Security. The legacy templates *Protect all network connections* and *Allow logging* were removed from GPO-WKS-Firewall, and Domain-profile logging was set in Advanced Security.

**Alternatives considered:** Keeping the legacy templates as the source for the Domain profile - rejected: two mechanisms for one setting, and the legacy templates cover only part of what Advanced Security manages.

**Consequences:** One tool to read and change firewall policy. Because the storage is shared, GPO reports still list the corresponding legacy settings as *Enabled* when they are set through Advanced Security; this is expected and is not a second configuration. Removing the legacy settings also removed the Domain profile's *Firewall state: On*; it was set in Advanced Security on the same day, and all three profiles are now defined there.

## D-040 - Separate data disk on FS01

**Context:** FS01 will hold the department shares (Phase 12), with NTFS permissions, Shadow Copies and backup (Phase 16).

**Decision:** FS01 has a second NVMe disk of 40 GB, formatted NTFS as `D:` with the label *Data*. All shares live on `D:`; the system disk holds only Windows.

**Alternatives considered:** Shares on the system volume - rejected: user data filling the disk would stop the server, and permissions, shadow copies and backups would mix system and user data.

**Consequences:** A full data volume does not take the operating system down. NTFS permissions, VSS and the backup in Phase 16 apply to one volume that contains only company data.

## D-041 - Server computer accounts pre-staged in the Servers OU

**Context:** New computers are created in the Workstations OU (D-018). A server joined there would first receive the workstation GPOs — baseline, workstation firewall, Windows Update with short restart deadlines — and would not be covered by the WinRM restriction.

**Decision:** The computer account `FS01` was created in `OU=Servers` from WKS-001 with `New-ADComputer` before the join. `Add-Computer` on FS01 then used the existing account.

**Alternatives considered:** Joining into Workstations and moving the object afterwards - rejected: the server runs with the wrong policies until it is moved. `Add-Computer -OUPath` - equally valid for placing the object; pre-staging was chosen because the account exists, with its description, before the server touches the domain, and it is the usual pattern when join rights are delegated (Phase 14).

**Consequences:** FS01 had the server policies from its first restart in the domain. Pre-staging is part of the build procedure for every server (BK01 in Phase 16).

## D-042 - No snapshot of FS01 before the domain join

**Context:** D-016 used a temporary snapshot for DC01. The question came up again for FS01.

**Decision:** No snapshot was taken. FS01 was a fresh server with no data and no roles, and rebuilding it takes about an hour.

**Alternatives considered:** A pre-join snapshot - rejected as unnecessary: restoring it would be safe, but would only return a workgroup server that is quicker to rejoin than to restore. Snapshots of a member server after the join are avoided altogether, because the computer account password changes over time and a restore can break the secure channel.

**Consequences:** FS01 is protected by rebuild until it holds data; from Phase 16 its data is protected by Shadow Copies and Windows Server Backup.

## D-043 - AGDLP with one domain local group per resource and access level

**Context:** Phase 07 created the global groups by department (D-021). Phase 12 grants them access to the department shares on FS01.

**Decision:** NTFS permissions are granted only to domain local groups named `DL_FS_<share>_<RW|RO>`, never to user accounts or global groups. Each department's `GG_*` group is a member of `DL_FS_<department>_RW` and of `DL_FS_Company_RW`. Management reads Finance through `DL_FS_Finance_RO`, which contains `GG_MANAGEMENT`. The groups and nestings are created by [`scripts/12-New-FileShareGroups.ps1`](../scripts/12-New-FileShareGroups.ps1).

**Alternatives considered:** Global groups directly on the ACLs (AGP) - rejected: every change to who may use a resource would mean editing ACLs on the server, and an ACL would not show which access level a group stands for. User accounts on ACLs - rejected: unmanageable, and access stays behind on files after people move or leave.

**Consequences:** Changing access means changing a group membership, with no change on FS01. `DL_FS_Finance_RO` shows the benefit: management's read access to Finance is one membership, not a new ACL entry. A membership change takes effect at the user's next logon, because the groups are in the Kerberos ticket from logon; an open SMB session can keep the old access after a removal (INC007, D-072). Eight domain local groups exist for two shares; each new share or access level adds one.

## D-044 - Broad share permissions, access controlled in NTFS

**Context:** Access to a file over SMB is limited by both the share permissions and the NTFS permissions; the more restrictive of the two applies.

**Decision:** Both shares grant `Authenticated Users` Change and `Administrators` Full Control. All access decisions are made in NTFS.

**Alternatives considered:** Matching group permissions on the shares as well - rejected: two places to keep in step, and a mismatch is hard to see. `Everyone` Full Control on the share - rejected: Full Control over the network would let users change permissions.

**Consequences:** There is one place to read and change who has access. Change rather than Full Control matters because users own the files they create (check 22): an owner can normally change a file's permissions, but over these shares the share permission does not allow it. Administrators manage permissions remotely through Full Control on the share or with `Invoke-Command` on FS01.

## D-045 - Department folders protected from deletion and renaming

**Context:** A group with Modify on a department folder can delete or rename the folder itself, and with it the whole department's data.

**Decision:** On each data folder (Company and every department folder) the RW group has, on the folder itself, only Read & Execute, Create files and Create folders (`RX,WD,AD`). Modify is granted to subfolders and files only (`(OI)(CI)(IO)(M)`). The same model applies to `D:\Shares\Departments`, where Authenticated Users have Read & Execute on that folder only. `D:\Shares` does not inherit from `D:\`; it has only SYSTEM and Administrators. Implemented in [`scripts/12-New-FileShares.ps1`](../scripts/12-New-FileShares.ps1).

**Alternatives considered:** Modify on the whole folder tree - rejected: one wrong drag-and-drop removes a department share. Keeping inheritance from `D:\` - rejected: the default entries give the local Users group access to the whole volume.

**Consequences:** Users add, edit and delete content but cannot remove or rename the department folder (check 16). They can still delete everything inside it, so Shadow Copies and backup remain necessary (Phase 16). The model is more complex than plain Modify and must be explained in the share documentation.

## D-046 - Access-Based Enumeration on both shares

**Context:** `\\FS01\Departments` contains all six department folders. Without ABE every user sees every department's name.

**Decision:** ABE is enabled on `Company` and `Departments`. Users see only the folders they can open.

**Alternatives considered:** One share per department - rejected: six shares to manage and six mappings that cannot share one drive letter. Leaving ABE off - rejected: the folder structure is visible to everyone and users try to open folders they cannot use.

**Consequences:** A user without access gets no "access denied" message. The folder does not appear, PowerShell says the path does not exist and Explorer shows a network error with code `0x80004005` (check 19, LL-049). Help desk procedures must start a "missing folder" or "network error" call on these shares by checking group membership.

## D-047 - Drive mappings through Group Policy Preferences with item-level targeting

**Context:** Every user needs the company share and their own department share, mapped without logon scripts.

**Decision:** One GPO, `GPO-USR-Drive-Mappings`, linked to `OU=Users`. `P:` maps `\\FS01\Company` for everyone. Six `T:` items map `\\FS01\Departments\<department>`, each with item-level targeting *the user is a member of `PAKNAOO\GG_<DEPARTMENT>`*. All items use the Update action with Reconnect on.

**Alternatives considered:** One GPO per department OU - rejected: six GPOs for one setting, and mappings would follow the OU instead of the group membership that also grants access. A logon script - rejected: harder to read and audit than preferences. The Replace action - rejected: it deletes and recreates the drive at every policy refresh.

**Consequences:** Mapping follows group membership, the same thing that grants access. Targeting uses the global groups, while NTFS uses the domain local groups (D-043). The targeting must be checked by group name in the XML report, because the group search in the editor also matched `GG_IT_HELPDESK` for `GG_IT` (LL-054). *Remove this item when it is no longer applied* is off, so a drive is not removed automatically when a user leaves a group; how a mover's old `T:` behaves is part of INC004 in Phase 19. For a user in two department groups, see the D-047 update.

## D-048 - Server-side scripts run with Invoke-Command -FilePath

**Context:** The share script must run on FS01 (Server Core). WKS-001 is the only administration and WinRM source (D-030, D-035). On WKS-001, a Windows 11 client, the execution policy is Restricted by default, and the group script was refused.

**Decision:** The FS01 script is run from WKS-001 with `Invoke-Command -ComputerName fs01 -FilePath …`. The script is not copied to the server and no administrative share is used. For local scripts on WKS-001 the execution policy is changed only for the current PowerShell process (`Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass`). The permanent setting for WKS-001 is decided in Phase 14.

**Alternatives considered:** Copying the script to FS01 through `C$` and running it there - rejected: leaves copies on servers and needs administrative shares. Changing the execution policy for the machine on WKS-001 now - rejected: a lasting change made ad hoc rather than by policy.

**Consequences:** `-FilePath` sends the script's content as a script block, so the execution policy on FS01 does not apply. The process-scoped change ends when the window closes. Execution policy is not a security boundary; restricting what code may run is a task for AppLocker or WDAC, not for this setting.

## D-049 - Firewall rules built on aliases

**Context:** The restrictive policy replaces the TEMP-BUILD rules (D-007) with explicit rules on three interfaces. The same hosts and port sets appear in several rules.

**Decision:** Rules refer only to aliases with a type prefix: `H_` for hosts (`H_DC01` 10.20.20.10, `H_FS01` 10.20.20.20, `H_WKS001` 10.20.10.100), `N_` for networks (`N_LAB` 10.20.0.0/16) and `P_` for port groups (`P_AD_TCP` 53, 88, 135, 389, 445, 464, 636, 3268, 3269; `P_AD_UDP` 53, 88, 123, 389, 464; `P_RPC_DYN` 49152–65535; `P_WEB` 80, 443; `P_ADMIN` 5985, 5986, 9389).

**Alternatives considered:** Addresses and ports typed into each rule - rejected: a change of address or port means editing several rules, and a rule does not say what it is for.

**Consequences:** A rule reads as intent ("USERS → H_DC01 on P_AD_TCP"). A host moving address or a port being added is one alias change. New hosts — WKS-002 (Phase 15), BK01 (Phase 16) — get an alias and reuse the existing port groups.

## D-050 - An explicit, logged default-deny rule at the end of each interface

**Context:** OPNsense blocks anything no rule passes, but that built-in rule appears in the log as *Default deny / state violation rule* for every interface alike.

**Decision:** Each interface ends with its own block rule, `BLOCK: <interface> default deny`, with logging on. Pass rules are not logged, except the DHCP rule on USERS (D-026).

**Alternatives considered:** Relying on the built-in default deny - rejected: the label does not name the interface or the policy. Logging pass rules too - rejected: the log would be dominated by normal traffic.

**Consequences:** The Live View shows what was refused, by interface, which is what needs investigating. Allowed traffic is proven by functional tests, not by the log: a missing log line does not show that traffic passed (LL-061). Broadcast noise and QUIC appear in the log and are documented as expected (Phase 13 validation).

## D-051 - Administrative ports to the servers only from WKS-001

**Context:** D-035 restricts WinRM on the servers' own firewalls to WKS-001 (10.20.10.100). The traffic inventory showed that RSAT on WKS-001 also uses Active Directory Web Services on TCP 9389.

**Decision:** On USERS, `P_ADMIN` (WinRM 5985/5986 and ADWS 9389) is passed only from `H_WKS001` to the SERVERS network. RDP to the servers is not passed from anywhere.

**Alternatives considered:** WinRM from the whole USERS segment, relying on the host rule - rejected: one layer only. Leaving ADWS in the general AD port group - rejected: every workstation would reach the AD management interface that only the administration workstation needs.

**Consequences:** Remote administration is limited in two layers, the network and the host (D-035). The DHCP reservation for WKS-001 (D-035) is now required by both. A second administration workstation needs its own alias and rule.

## D-052 - Internet access only over TCP 80 and 443

**Context:** Workstations and servers need the internet for Windows Update, Defender and browsing. Under TEMP-BUILD they could reach any port.

**Decision:** USERS and SERVERS may reach destinations outside `N_LAB` only on TCP `P_WEB` (80, 443). QUIC (UDP 443) is not allowed.

**Alternatives considered:** Allowing UDP 443 as well - rejected: it adds a second protocol to every web connection that the firewall cannot inspect as easily, with no benefit in this lab. Blocking port 80 - rejected: some update and certificate-revocation traffic still uses HTTP.

**Consequences:** Clients try QUIC first and fall back to TCP 443; HTTPS works (status 200). The rejected QUIC packets are logged as expected noise.

## D-053 - DNS and NTP to the internet only from DC01

**Context:** The domain resolves names through DC01, which forwards to Unbound on FW01 (D-011), and takes its time from DC01 as the PDC (D-014).

**Decision:** On SERVERS, DC01 alone may send DNS to FW01 (TCP/UDP 53) and NTP to the internet (UDP 123). Workstations reach DNS and NTP only on DC01 (`P_AD_UDP`). Direct DNS to public resolvers and NTP to public servers are blocked.

**Alternatives considered:** Allowing outbound DNS and NTP from all hosts - rejected: hosts could bypass the domain's resolver and time hierarchy, and DNS to the internet is a common channel for getting round other controls.

**Consequences:** Name resolution and time follow one path that can be logged and troubleshot (INC003 in Phase 19, INC011 in Phase 17). A host configured with a public DNS server fails visibly instead of working around DC01.

## D-054 - Web GUI and SSH on MGMT only; SSH by key only

**Context:** The web GUI listened on every interface (a known gap recorded during the build), so any segment could reach the login page, protected only by the build-time rules.

**Decision:** The web GUI and SSH listen only on MGMT (10.20.40.254). SSH is enabled for administration and inspection, with password login off; root logs in with an ED25519 key protected by a passphrase. The private key stays on the host and never enters the repository.

**Alternatives considered:** Keeping SSH off - rejected: SSH gives a shell for checks such as `sockstat` and for recovery. Password login - rejected: open to guessing; a key with a passphrase needs both the file and the secret.

**Consequences:** From USERS and SERVERS the GUI and SSH are unreachable twice over: blocked by the interface rules and not listening. Root login is a lab limitation; in production there would be a named administrator account with `sudo` and root login would be off. The key must be backed up with the host's other secrets.

## D-055 - MGMT has no access to the lab segments

**Context:** D-001 makes MGMT the host's way into the lab, for firewall administration. The *Default allow LAN* rules on MGMT allowed the host to reach every segment.

**Decision:** The *Default allow LAN* rules on MGMT were removed. MGMT ends with `BLOCK: MGMT default deny`; the automatic anti-lockout rules still allow the host to reach the GUI and SSH on FW01.

**Alternatives considered:** Allowing the host to manage the Windows servers directly - rejected: it would bypass WKS-001 as the single administration point (D-030, D-035).

**Consequences:** The host manages FW01 only; Windows administration happens on WKS-001. Monitoring from MGMT (repository 2) will need its own narrow rules, for example ICMP to the servers.

## D-056 - Cutover procedure: inventory, explicit rules, disable, test, delete

**Context:** Replacing an allow-all rule risks cutting off traffic nobody listed.

**Decision:** The cutover followed five steps: log the TEMP-BUILD rules and record the real traffic in the Live View; build the explicit rules above them; disable, not delete, TEMP-BUILD; run functional and negative tests with new connections; delete TEMP-BUILD only after the tests passed.

**Alternatives considered:** Writing the policy from a planned port list and deleting TEMP-BUILD at once - rejected: the inventory found ADWS (9389), which the planned list missed (LL-056), and a disabled rule is a one-click rollback.

**Consequences:** The temporary arrangement of D-007 is closed for USERS, SERVERS and MGMT. Existing connections survive a rule change because pf keeps their state, so tests after a cutover must open new connections (LL-059); in production a cutover belongs in a maintenance window.

## D-057 - ICMP echo only inside the lab

**Context:** Ping is the first diagnostic tool, but it has no business purpose towards the internet.

**Decision:** USERS and SERVERS may send ICMP to `N_LAB` only. ICMP to the internet is blocked.

**Alternatives considered:** ICMP everywhere - rejected: no lab task needs it, and outbound ICMP can carry data. No ICMP at all - rejected: troubleshooting inside the lab depends on it.

**Consequences:** Ping works for diagnostics between segments, subject to each host's own firewall (servers drop echo by default, LL-046). Testing internet reachability uses HTTPS, not ping.

## D-058 - DHCP Server on DC01 starts delayed

**Context:** DC01 is the only domain controller and also the DHCP server. On a lab start the DHCP Server service checked its authorisation in AD before AD DS was ready, marked itself unauthorised and ignored all clients until its next check an hour later. This happened on 2026-11-25 and again on 2026-12-01 ([INC012](../incidents/INC012-dhcp-server-not-authorised-at-boot.md)).

**Decision:** The DHCP Server service on DC01 starts as *Automatic (Delayed Start)*. The operating rule stays: start the workstations only when DC01 is fully up.

**Alternatives considered:** Start-order discipline alone - rejected: the fault happened on DC01 itself, between two of its own services, whatever the order of the VMs. `Restart-Service DHCPServer` after every start - rejected as a permanent fix: a manual step that is easy to forget; it remains the quick workaround. DHCP failover with a second server - out of scope for a single-DC lab.

**Consequences:** DHCP is unavailable for about 2.5 minutes after DC01 starts (2 min 32 s and 2 min 30 s in the two tests). A client that starts in that window gets an APIPA address briefly and recovers at its next retry, within minutes instead of an hour.

## D-059 - Role groups for the adm- accounts

**Context:** D-019 created separate `adm-` accounts with no privileged membership; their rights were to come from delegation in Phase 14.

**Decision:** Two role groups carry the rights. `GG_IT_HELPDESK` holds the help desk role (the two IT support technicians); `GG_IT_SYSADMINS` holds systems administration (the systems administrator and the IT manager) and is a member of `GG_IT_HELPDESK`, so it inherits every help desk right. Delegations are granted to the groups only. Implemented in [`scripts/14-Set-ADDelegation.ps1`](../scripts/14-Set-ADDelegation.ps1).

**Alternatives considered:** Rights granted directly to accounts - rejected: they cannot be reviewed or moved when someone changes role. Domain Admins for the IT staff - rejected (D-019).

**Consequences:** Rights follow the role, and a change of role is a change of membership. No `adm-` account is a Domain Admin. The built-in Administrator remains the break-glass account and is still used for configuration work such as the schema change in this phase.

## D-060 - Help desk delegation scope

**Context:** The common help desk calls are a forgotten password, a locked account and access to a department share.

**Decision:** `GG_IT_HELPDESK` may, on user objects in `OU=Users` only: reset the password, read and write `lockoutTime` (unlock) and read and write `pwdLastSet` (must change password at next logon). It may write `member` on the six department groups (`GG_MANAGEMENT`, `GG_FINANCE`, `GG_SALES`, `GG_OPERATIONS`, `GG_HR`, `GG_IT`) and on nothing else. Not delegated: `OU=Admin Accounts`, the built-in Administrator in `CN=Users`, the `GG_IT_*` role groups, the `DL_FS_*` resource groups and every other user attribute.

**Alternatives considered:** Account Operators - rejected: a legacy group with broad rights over most user and group accounts in the domain. Full Control on `OU=Users` - rejected: far more than the calls need. Write `member` on all groups - rejected: the help desk could add itself to `GG_IT_SYSADMINS` or change resource groups directly.

**Consequences:** The help desk cannot touch the `adm-` accounts or the role and resource groups (tested). Residual risk: the help desk can add any user — its members' own standard accounts included — to a department group and so reach that department's data. This is mitigated by audit: 4728 and 4729 name the `adm-` account that made the change.

## D-061 - Computer accounts: quota 0, creation delegated per OU

**Context:** D-029 left `ms-DS-MachineAccountQuota` at its default of 10 until delegation was in place.

**Decision:** The quota is 0. `GG_IT_HELPDESK` may create and delete computer objects in `OU=Workstations`, and `GG_IT_SYSADMINS` in `OU=Servers`, with the rights a join needs on those objects: reset password, account restrictions, and validated writes to the DNS host name and service principal names.

**Alternatives considered:** Keeping the quota at 10 - rejected: any domain user can create up to ten computer accounts, which are a known foothold for several attacks on AD. One group for both OUs - rejected: the help desk would control server accounts.

**Consequences:** Joining a computer needs an `adm-` account with the right role: WKS-002 (Phase 15) is joined by the help desk, BK01 (Phase 16) by a systems administrator. The break-glass join of D-029 is no longer needed.

## D-062 - Windows LAPS with backup to AD and encryption

**Context:** The local administrator passwords on WKS-001 (`wksadmin`) and FS01 (Administrator) were set by hand at installation and never changed.

**Decision:** Windows LAPS, built into Windows, manages those passwords. They are stored in AD and encrypted. The schema was extended with `Update-LapsADSchema` — an irreversible change, made with explicit approval.

**Alternatives considered:** Legacy Microsoft LAPS (MSI) - rejected: deprecated, and it stores the password in a clear-text attribute. No LAPS - rejected: hand-set local passwords are rarely changed and are often the same on many machines.

**Consequences:** Every managed machine has a unique local administrator password that rotates every 30 days and after use. The DSRM password on DC01 is not managed; Windows LAPS can do this on domain controllers, as a possible later extension. DC01 has no backup of the extended schema until Phase 17.

## D-063 - LAPS policy per tier

**Context:** Help desk staff need workstation passwords; server passwords belong to systems administration.

**Decision:** Two GPOs, [`GPO-WKS-LAPS`](../scripts/14-New-LapsGpos.ps1) on Workstations (managed account `wksadmin`, decryptor `GG_IT_HELPDESK`) and `GPO-SRV-LAPS` on Servers (built-in Administrator, decryptor `GG_IT_SYSADMINS`). Each decryptor is written as a SID. The AD permissions to read and reset the passwords are granted per OU to the same group. Both use 20 characters, full complexity, 30 days and a history of 6.

**Alternatives considered:** One GPO with one decryptor - rejected: the help desk could read server passwords. The default decryptor, Domain Admins - rejected: no separation of roles.

**Consequences:** A password is protected twice: the AD read permission on the attribute and the right to decrypt it. A Domain Admin can read the encrypted attribute but gets `Unauthorized` when decrypting (tested). That is accountability, not a security boundary: a Domain Admin can add itself to the decryptor group, and the change is logged.

## D-064 - Machine inactivity limit for every account

**Context:** D-037 locks the screen through a user policy on `OU=Users`. The `adm-` accounts, the built-in Administrator and local accounts are outside that OU and were not covered.

**Decision:** `GPO-CMP-Inactivity-Lock` sets *Interactive logon: Machine inactivity limit* to 900 seconds and is linked to Workstations, Servers and Domain Controllers. It was created with PowerShell, the setting was made in GPMC (D-031) and checked in the XML report, and only then was it linked.

**Alternatives considered:** Linking `GPO-USR-Screen-Lock` to `OU=Admin Accounts` too - rejected: it would not cover the built-in Administrator in `CN=Users` or local accounts. Moving the built-in Administrator into an OU - rejected: no benefit over a computer setting.

**Consequences:** Any unattended session locks after 15 minutes, on every machine and for every account. Staff keep the 10-minute user lock of D-037, which comes first. The gap recorded in D-037 is closed.

## D-065 - Execution policy RemoteSigned on workstations by GPO

**Context:** Windows 11 defaults to Restricted, so scripts on WKS-001 ran with a process-scoped Bypass (D-048).

**Decision:** `GPO-WKS-Security-Baseline` turns on script execution with the policy RemoteSigned. Servers keep their default, RemoteSigned.

**Alternatives considered:** AllSigned - rejected: the lab has no code-signing certificate. Unrestricted - rejected: downloaded scripts would run with only a warning.

**Consequences:** Local scripts run; scripts marked as downloaded must be unblocked deliberately. Machine policy takes precedence over every other scope, so the process-scoped Bypass of D-048 no longer overrides it. As D-048 says, execution policy is not a security boundary.

## D-066 - NetBIOS over TCP/IP disabled

**Context:** Name resolution in the domain uses DNS only (D-025). NetBIOS broadcasts filled the firewall log (Phase 13) and NetBIOS name service is open to spoofing on the local segment.

**Decision:** NetBIOS over TCP/IP is disabled: on USERS through the DHCP vendor class *Microsoft Windows 2000 Options*, option 001 = 2, and on DC01 and FS01, which have static addresses, on the network adapter.

**Alternatives considered:** Leaving it enabled - rejected: broadcast noise and a spoofing surface with no use in the lab. Setting each workstation's adapter by hand - rejected: not central, and new workstations would be missed.

**Consequences:** Names are resolved by DNS only; the DC locator, secure channels, SMB by short name and Group Policy were tested afterwards. UDP 137/138 no longer appear in the FW01 log. New DHCP clients get the setting automatically; BK01, with a static address, will need the adapter setting.

## D-067 - Inbound TCP 135 and TCP/UDP 7680 blocked on workstations

**Context:** Built-in local rules accepted TCP 135 (Remote Assistance DCOM-In) and TCP/UDP 7680 (Delivery Optimization) on workstations from anywhere (D-036 update). OPNsense blocks them between segments since Phase 13, but not inside USERS.

**Decision:** `GPO-WKS-Firewall` has three inbound Block rules on all profiles: `WKS-Block-RPC-EPM-In` (TCP 135), `WKS-Block-DO-TCP-In` and `WKS-Block-DO-UDP-In` (7680). A Block rule takes precedence over the local Allow rules, which stay in place (D-036). `GPO-WKS-Security-Baseline` sets Delivery Optimization to HTTP-only downloads (`DODownloadMode` 0).

**Alternatives considered:** *Apply local firewall rules: No* - rejected: it would drop every local rule at once, including ones that applications need. Disabling the built-in rules on each workstation - rejected: not central, and every new workstation would arrive with them enabled.

**Consequences:** No inbound RPC or DCOM to workstations: Remote Assistance, remote WMI and remote Computer Management to workstations are not available. This is accepted, because workstations are not managed or monitored over RPC. Port 7680 no longer listens. The end-to-end test from a second workstation is planned for Phase 15. This closes the D-036 update.

## D-068 - Share folders without an explicit owner entry

**Context:** Phase 12 found an explicit `BUILTIN\Administrators:(F)` on each share folder that the script did not set. It comes from `CREATOR OWNER` on `D:\`: when a folder is created, that entry becomes an explicit entry for the folder's owner, and disabling inheritance on the parent later does not remove it (LL-077).

**Decision:** The entry was removed from the eight share folders with `icacls /remove:g`. [`scripts/12-New-FileShares.ps1`](../scripts/12-New-FileShares.ps1) is to be changed so that `D:\Shares` gets its protected ACL before any subfolder is created.

**Alternatives considered:** Leaving the entry - rejected: harmless today, but an ACL that no script or document explains is the kind of entry that hides a real change later. Removing `CREATOR OWNER` from `D:\` - rejected: the root of the volume is not where the share model is defined.

**Consequences:** The share folders now carry only the entries of D-043 and D-045 plus inherited SYSTEM and Administrators. Until the script is changed, a rebuild from it recreates the entry.

## D-068 update (2026-12-03) - Share script fixed

**Change:** [`scripts/12-New-FileShares.ps1`](../scripts/12-New-FileShares.ps1) now has a `Root` section that creates `D:\Shares` and applies its protected ACL before any subfolder is created, and removes an explicit owner entry from the share folders if one is present (`Remove-OwnerEntry`).

**Validation:** run against FS01 on 2026-12-03: sections in the order `Root` → `Folders` → `NTFS`, `no explicit owner entry` on all eight folders, shares unchanged ([Phase 15 validation](../evidence/phase-15-wks002/validation.md), checks 1–3). The gap recorded in D-068 is closed.

## D-047 update (2026-12-04) - A user in two department groups

**Finding:** with both `GG_SALES` and `GG_FINANCE` in his token, `liam.murray` got one `T:`, mapped to **Sales**. Finance was still reachable by its UNC path. The drive map items are ordered P:, Finance, Management, Sales, Operations, HR, IT; the result fits "the last matching item wins", but that is not proven — the user's existing persistent mapping and asynchronous processing could also play a part.

**Decision:** no change now. If a user ever needs two departments, give the second department its own drive letter or make the targeting mutually exclusive.

**Consequences:** a user in two department groups sees one department on `T:`, the one lower in the list as far as tested.

## D-069 - Static MAC address on every lab VM

**Context:** WKS-002 came up with a VMware-generated MAC, `00:0C:29:DA:EB:31`. All other lab VMs have a static `00:50:56` address, written with the *Generate* button. DHCP reservations depend on the MAC (D-035), and so does the interface assignment on FW01 (LL-003).

**Decision:** every lab VM has a static MAC in the `00:50:56` range (`addressType = "static"` in the `.vmx`). WKS-002 was set to `00:50:56:3A:16:02` and its reservation re-created with that address.

**Alternatives considered:** keeping the generated address - rejected: VMware can generate a new one when a VM is moved or copied, which breaks the reservation without any visible error.

**Consequences:** reservations and firewall rules that depend on an address stay valid after a VM is moved. A new VM needs the MAC set before its reservation is created; BK01 in Phase 16 follows the same step.

## D-070 - OWNER RIGHTS on the computer OUs

**Context:** with delegated joins (D-061) the account that creates a computer object becomes its owner, and an owner has implicit rights to read and change the object's permissions. Tested: `adm-ewan.campbell`, owner of WKS-002, granted himself write access to `msDS-AllowedToActOnBehalfOfOtherIdentity` — the attribute behind resource-based constrained delegation — which the help desk was never given.

**Decision:** an `OWNER RIGHTS` (S-1-3-4) entry with Read Control only is set on `OU=Workstations` and `OU=Servers`, inherited by computer objects (`dsacls <OU> /I:S /G "OWNER RIGHTS:RC;;computer"`). When this entry is present, the owner gets only the rights it grants instead of the implicit ones.

**Alternatives considered:** changing the owner to Domain Admins after each join - rejected: a manual step that is easy to forget, and the account-reuse check introduced with KB5020276 relies on the owner of an existing computer account. Leaving it - rejected: a path from a help desk account to rights it was never delegated.

**Consequences:** owners keep ownership but can no longer change permissions; tested on WKS-002 and on a newly created `TEST-HD03`. The delegated create and delete still work. The entry applies to existing and future computer objects in both OUs.

## D-071 - Workstation join procedure

**Context:** the first join of WKS-002 by the help desk failed with *Access is denied*. The cause was local: the PowerShell window was not elevated, and the request never reached DC01 (LL-079).

**Decision:** a workstation is renamed locally first (`Rename-Computer`, restart), then joined with the help desk `adm-` account from an elevated window, without `-NewName` in the join.

**Alternatives considered:** renaming during the join - rejected: it can need the right to rename an existing computer account, which the help desk deliberately does not have.

**Consequences:** the join uses only the delegated rights of D-061. A refusal now points at AD rather than at the local session.

## D-072 - Immediate revocation of share access

**Context:** INC007 showed that removing a user from a group does not end access in an existing session: eight minutes after the removal the user could still read the files.

**Decision:** when access must end at once: remove the membership; close the user's SMB sessions on the file server (`Close-SmbSession`); purge the user's Kerberos tickets on the client (`klist purge`) or log the user off.

**Alternatives considered:** waiting for the next logon - rejected for urgent cases: access can last as long as the session. Disabling the account - kept for leavers, not for a wrong group.

**Consequences:** tested in INC007: access ended when the SMB session was closed, and after `klist purge` the folder was hidden by ABE. The steps need access to the file server, so they belong to systems administration or are escalated by the help desk.

## D-073 - Fast logon optimisation left at the Windows default

**Context:** in INC007, a returning user's logon was a cached logon (event 4624, Logon Type 11). The local token and the drive-mapping targeting used the groups from the previous logon, while network access used fresh Kerberos tickets with the new groups.

**Decision:** *Always wait for the network at computer startup and logon* stays not configured, as Windows sets it by default.

**Alternatives considered:** enabling the setting - rejected for now: every logon becomes slower. To be reconsidered if drive-mapping calls after group changes become common.

**Consequences:** after a group change, drive mappings and `whoami /groups` can need a second logon, while access to the share may already have changed. The help desk procedure says so.

## D-074 - BACKUP segment rules and exceptions on FW01

**Context:** BK01 is the first host on the BACKUP segment, which had no rules and blocked everything since Phase 13. It needs AD, DNS and time from DC01, Windows Update, and two inbound paths: backup data from FS01 and administration from WKS-001.

**Decision:** on BACKUP, in order: `H_BK01` → `H_DC01` on `P_AD_TCP`, `P_AD_UDP` and `P_RPC_DYN`; ICMP from BACKUP net to `N_LAB` (D-057); `H_BK01` → not `N_LAB` on `P_WEB` (D-052); then the logged block `BLOCK: BACKUP default deny` (D-050). On SERVERS, `H_FS01` → `H_BK01` TCP 445, above the block. On USERS, `H_WKS001` → `H_BK01` `P_ADMIN`, below the server administration rule (D-051). New alias `H_BK01` = 10.20.30.10.

**Alternatives considered:** allowing SERVERS ↔ BACKUP broadly - rejected: the backup target would be reachable from every server.

**Consequences:** only FS01 can write to BK01 over SMB, and only WKS-001 can manage it. Tested from BK01 before the join: LDAP to DC01 and HTTPS to the internet open; WinRM to DC01 and SMB to WKS-001 refused and logged.

## D-075 - BK01 time set before the domain join

**Context:** BK01's clock was about eight hours ahead after installation, most likely from the time zone chosen at install (not proven). VMware time synchronisation is disabled (D-015) and internet NTP is blocked for everything but DC01 (D-053), so the clock could not correct itself.

**Decision:** before the join, DC01 was set as a manual source: `w32tm /config /manualpeerlist:10.20.20.10 /syncfromflags:manual /update`, then a resync.

**Alternatives considered:** joining with the clock eight hours ahead - not an option: Kerberos, which the join uses, rejects a clock difference above five minutes by default.

**Consequences:** after the join BK01 took its time from the domain hierarchy without further action; the manual peer setting does not need to be undone (LL-091).

## D-070 update (2026-12-06) - OWNER RIGHTS confirmed on OU Servers

**Validation:** `adm-sophie.clarke`, owner of BK01, tried to grant herself write access to `msDS-AllowedToActOnBehalfOfOtherIdentity` and got *Access is denied* ([Phase 16 validation](../evidence/phase-16-backup/validation.md), checks 14–17). The first attempt was run by mistake as the Administrator; it succeeded, and every explicit entry of `adm-sophie.clarke` on BK01 was then removed with `dsacls /R` before the real test.

**Limitation:** `OWNER RIGHTS` replaces only the owner's implicit rights. It does not remove the explicit entries granted to the creator of a computer object. On BK01 these were an entry without an object type (DeleteTree, ExtendedRight, Delete, GenericRead) and entries on `msDS-AllowedToActOnBehalfOfOtherIdentity`, Account Restrictions, validated writes to SPN and DNS host name, `sAMAccountName`, `displayName`, `description` and Logon Information. The listing was taken after the mistaken grant, so it does not show which of them existed before it. On BK01 and WKS-002 these entries are gone, removed by `/R`; on future computer objects they will be present. How to handle them is part of Phase 18.

## D-076 - Server-to-server shares with least privilege on both layers

**Context:** user shares grant broad share permissions and control access in NTFS (D-044). BK01's shares have a different purpose: each has a single, known writer.

**Decision:** `Backup$` grants Change only to `svc-backup`, `Status$` only to `FS01$`; both grant Full to Administrators and use `EncryptData`. NTFS on `E:\Backup` and `E:\Status`: SYSTEM and Administrators Full, the one writer Modify, nothing inherited. Hidden share names (`$`).

**Alternatives considered:** the user-share model of D-044 - rejected: with a single writer per share, a broad share permission adds nothing, and a second restrictive layer still protects the data if one layer is misconfigured.

**Consequences:** any other account is refused at the share. The first ACL carried an unexplained owner entry from `CREATOR OWNER` (LL-090); [`scripts/16-New-BackupInfrastructure.ps1`](../scripts/16-New-BackupInfrastructure.ps1) removes every explicit entry with `/remove:g` before `/grant:r`.

## D-077 - Backup status marker written by FS01$ from a SYSTEM task

**Context:** repository 2 needs to tell whether the FS01 backup is current without reading the backup itself; the planned PRTG check reads the age of a marker file.

**Decision:** the task `\paknaoo\FS01-BackupStatusMarker` runs as SYSTEM on FS01, triggered by event 4 (backup finished successfully) in `Microsoft-Windows-Backup` with a 30-second delay. It runs `C:\Scripts\Write-BackupStatus.ps1`, which reads `Get-WBSummary` and writes JSON to `\\BK01\Status$\FS01_backup_status.json`: computer, last successful backup time, last result, number of versions and the time written, ISO 8601 with offset. The write goes out as the computer account `FS01$`. `C:\Scripts` allows only SYSTEM and Administrators.

**Alternatives considered:** running the script as `svc-backup` with a stored password - rejected: a password in a scheduled task or script for no gain, since the computer account can write without one.

**Consequences:** tested live: the marker was written about 30 seconds after event 4, and its owner on BK01 is `FS01$`. `LastSuccessfulBackupTime` is the start time of the backup. Anyone who could edit the script would run code as SYSTEM on FS01, hence the folder ACL.

## D-078 - Shadow Copies on FS01 D: as backup layer 1

**Context:** most restores are of a single file deleted or overwritten recently. Server Core has no Shadow Copies GUI.

**Decision:** shadow storage for `D:` on `D:`, maximum 4 GB (10 %). Copies daily at 19:00 and 20:00 by the task `ShadowCopyVolume{24fb4ee2-d308-441e-8b52-ce116e9b34dd}` (the Windows naming convention), SYSTEM, `vssadmin Create Shadow /AutoRetry=15`, run when available if missed. Triggers stored as local time without an offset, like the backup task.

**Alternatives considered:** the default Windows schedule, 07:00 and 12:00 on weekdays - rejected: it would never run in a lab that is on only in the evening (LL-093).

**Consequences:** users and the help desk can restore through Previous Versions. Copies live on the same volume as the data: they protect against deleted or overwritten files, not against the loss of the volume — that is layer 2. A new copy was not reachable by `@GMT` path until Previous Versions had listed the copies (LL-099).

## D-079 - Windows Server Backup of FS01 D: to BK01

**Context:** layer 2 must survive the loss of FS01's data volume.

**Decision:** Windows Server Backup on FS01: volume `D:` only, target `\\BK01\Backup$`, VSS copy backup, daily at 21:00. The system volume is not backed up.

**Alternatives considered:** a full server or bare-metal backup - not chosen: FS01 can be rebuilt (installation, domain join, [`scripts/12-New-FileShares.ps1`](../scripts/12-New-FileShares.ps1)); its data cannot.

**Consequences:** restoring a whole FS01 takes longer: rebuild, then restore `D:` (RPO and RTO note in Phase 17). The backup runs only when the lab is running at 21:00. Only one copy is kept on a network target (D-081). Tested by two scheduled backups and by INC009.

## D-080 - svc-backup in local Backup Operators on FS01

**Context:** the first `Set-WBPolicy` with `svc-backup` failed: a scheduled backup to a network share needs an account in the local Administrators or Backup Operators group (LL-094). The backup task then runs as that account.

**Decision:** `svc-backup` is a member of the **local** Backup Operators group on FS01 only. It has no domain groups. Description: *Windows Server Backup on FS01: local Backup Operators on FS01, write to \\BK01\Backup$ (phase 16, D-080)*. Password set once, entered twice, held only in the password manager.

**Alternatives considered:** the domain Backup Operators group - rejected: it applies to domain controllers and can back up the AD database. Domain Admins or local Administrators - rejected: far more than the task needs.

**Consequences:** the account can read every file on FS01 regardless of NTFS permissions — inherent to a backup account — so it must be protected. **Open risk:** as an ordinary domain user it can still log on interactively to workstations and servers. Denying interactive and remote desktop logon needs a user-rights GPO that must not remove *Log on as a batch job* on FS01, because the backup task runs as this account; moved to Phase 18, with a test that the 21:00 backup still runs.

## D-081 - One backup copy on the network target, accepted for the lab

**Context:** after a second backup, FS01 reported one version, and BK01 held only the newer folder: Windows Server Backup to a network share keeps one copy (`PreserveExistingBackup False`).

**Decision:** accepted. Version history comes from Shadow Copies on FS01 (up to 4 GB, two copies a day).

**Alternatives considered:** a dedicated backup disk for Windows Server Backup, expected to keep several versions (not tested in this lab), or a backup product with a retention policy - the production options. A rotation script on BK01 copying each backup to a dated folder - rejected for the lab: a workaround to maintain, not a fix.

**Consequences:** a file damaged or deleted and not noticed before the next 21:00 backup can be recovered only from Shadow Copies, which sit on the same disk as the data. Not tested: whether an interrupted backup destroys the previous copy.

## D-041 update (2026-12-06) - BK01 joined with -OUPath instead of pre-staging

**Finding:** BK01 was not pre-staged with `New-ADComputer`. It was joined from its own console with `Add-Computer -DomainName ad.paknaoo.test -OUPath 'OU=Servers,OU=Computers,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test' -Credential (Get-Credential 'PAKNAOO\adm-sophie.clarke') -Restart`. Checked from WKS-001: the object was created directly in `OU=Servers`; `mS-DS-CreatorSID` empty, so it was created through the systems administration delegation (D-061), not the machine account quota (LL-085); owner `adm-sophie.clarke`; `OWNER RIGHTS` ReadControl inherited (D-070); event 4741 on DC01 at 14:35:44 with subject `adm-sophie.clarke` ([Phase 16 validation](../evidence/phase-16-backup/validation.md), check 14).

**Decision:** for BK01, `Add-Computer -OUPath` replaced pre-staging.

**Alternatives considered:** pre-staging by the Administrator, as for FS01 - not used: `-OUPath` gives the same outcome as D-041 in one step. Without `-OUPath` the object would go to `OU=Workstations` (`redircmp`, D-018); with it, the server receives server policies from its first start.

**Consequences:** the creation event (4741) is attributed to a named systems administrator rather than the break-glass account. FS01 remains pre-staged, as built in Phase 11.

## D-082 - DC01 System State to a dedicated share on BK01, written by a SYSTEM task

**Context:** DC01 had no backup at all, including of the schema extended in Phase 14. DC01 is not restored from VMware snapshots after promotion (Architecture → DC01 → Recovery, D-016). A backup kept only on DC01 would be lost with the VM.

**Decision:** `wbadmin start systemstatebackup` writes to `\\BK01\DCBackup$`. It runs from a scheduled task as SYSTEM, so on the network it authenticates as the computer account `DC01$`; there is no password anywhere. Share and NTFS follow D-076: NTFS on `E:\DCBackup` grants SYSTEM and Administrators Full and `PAKNAOO\DC01$` Modify, with inheritance removed and no owner entry; the share grants Administrators Full and `DC01$` Change, with `EncryptData`. A new SERVERS rule passes `H_DC01` → `H_BK01` TCP 445 (*DC01 to BK01: SMB system state backup*), above `BLOCK: SERVERS default deny`.

**Alternatives considered:** a second local disk on DC01 - rejected: no protection against losing the VM. `wbadmin start backup -user -password` - rejected: a password on the command line. A service account in the domain Backup Operators group - rejected: a Tier 0 privilege (D-080). `wbadmin start systemstatebackup` accepts a UNC target but has no credential parameter, so its identity is whoever runs it; a SYSTEM task gives a fixed identity without a password, the same pattern as D-077.

**Consequences:** tested on 2026-12-09 and 2026-12-10: 21 files on BK01 owned by `DC01$`, `WindowsImageBackup` inheriting the three entries of `E:\DCBackup` ([Phase 17 validation](../evidence/phase-17-backup-recovery/validation.md), checks 11–19, 29–31). The network target keeps one copy, as for FS01 (D-081). **Accepted risk:** the backup contains the AD database, so **BK01 is now a Tier 0 asset**: anyone with administrative rights on BK01 can read it — Domain Admins and, through `GPO-SRV-LAPS`, `GG_IT_SYSADMINS`. `DC01$` can also delete its own backups. Mitigation in Phase 18. The backup has not been restored: DC01 is not restored in this lab.

## D-083 - Lab start-up order puts the backup target before its source

**Context:** the Windows Server Backup task on FS01 has `StartWhenAvailable True`. When 21:00 is missed because the lab is off, the backup catches up a few minutes after FS01 starts. On 2026-12-09 it ran before BK01 was up and failed (LL-103).

**Decision:** start order FW01 → DC01 → **BK01 → FS01** → WKS-001 (previously FS01 before BK01).

**Alternatives considered:** disabling `StartWhenAvailable` - rejected: loses the catch-up. Keeping the order - rejected: a failed backup at almost every start.

**Consequences:** validated on 2026-12-10: the catch-up succeeded and the status marker was written. If the lab is off at 21:00, the changes of a session are backed up at the start of the next one; between shutdown and the next start they exist only on FS01.

## D-084 - DC01 backup automation: one daily task, System State by age

**Context:** System State takes about 30 minutes on a 2 GB DC (28 and 36 minutes measured). Run every day, with catch-up, it would load DC01 at the start of almost every evening session. Configuration changes are more frequent and cheap to keep: GPO backup 427 KB, DHCP export 34 KB.

**Decision:** one script, `C:\Scripts\Start-DC01Backup.ps1` ([`scripts/17-Start-DC01Backup.ps1`](../scripts/17-Start-DC01Backup.ps1), version 2026-12-10.2), and one task, `\paknaoo\DC01-Backup`: SYSTEM, daily at 21:30 local time, `StartWhenAvailable`, two-hour limit. Each run:

1. `Backup-GPO -All` to `C:\Backup\GPO\<stamp>`;
2. `Export-DhcpServer -Leases` to `C:\Backup\DHCP\dhcp_export_<stamp>.xml`;
3. copies both to `\\BK01\DCBackup$\Config\<stamp>`;
4. keeps the newest seven versions locally and on BK01;
5. runs System State only when the last success, read from `C:\Backup\systemstate_last_success.txt`, is seven days old or more; `-IncludeSystemState` forces it.

The exit code is the number of failed steps (0 = success). The small steps run first, so a System State failure does not lose the exports. `C:\Scripts` and `C:\Backup` allow only SYSTEM and Administrators.

**Alternatives considered:** two tasks, daily configuration and Sunday System State - rejected: both would run at 21:30 on Sundays, and after a break both would catch up in the same minute into the same folder. Everything daily - rejected: load on DC01. Manual - rejected: nobody remembers.

**Consequences:** tested by a run without System State and by a run with the state file set to an old date ([Phase 17 validation](../evidence/phase-17-backup-recovery/validation.md), checks 25–33). RPO for AD is up to seven days plus the time to the next session. The trigger created with `New-ScheduledTaskTrigger` was stored with `+00:00` and was reset to local time without an offset, consistent with the FS01 triggers (LL-107). DC01 memory stays at 2 GB: 22 % free during System State, 38 % after; to be revisited if monitoring in repository 2 shows sustained pressure. Open: the first automatic weekly System State (due from 2026-12-17) has to show the NTDS and Dhcp Jet Writer lines in the log of version .2.

## D-085 - Protect OU=Domain Controllers from accidental deletion

**Context:** the Phase 17 and Phase 18 checks showed every OU under `OU=PAKNAOO` protected, but not the built-in `OU=Domain Controllers`.

**Decision:** `ProtectedFromAccidentalDeletion = True` on `OU=Domain Controllers`.

**Alternatives considered:** keeping the default - rejected: the OU holds the only DC and the link of the Default Domain Controllers Policy.

**Consequences:** an explicit Deny Everyone `Delete, DeleteTree` entry on the OU; reversible. Validated in the [Phase 18 validation](../evidence/phase-18-audit-hardening/validation.md), check 12, and kept by the Phase 18 script.

## D-086 - SACL on OU=PAKNAOO for directory change auditing

**Context:** *Directory Service Changes* auditing is enabled on DC01 (GPO-Audit-Policy), but the only audit entries on `OU=PAKNAOO` were the two inherited defaults: Everyone, WriteProperty, Success, on `gPLink` and `gPOptions` of OUs. A test showed that creating and deleting an OU and a group produced only the Account Management events for the group, and nothing for the OU.

**Decision:** one explicit audit entry on `OU=PAKNAOO`: Everyone, Success, `CreateChild, DeleteChild, Delete, DeleteTree, WriteProperty`, all properties, inherited by all descendants.

**Alternatives considered:** an entry on the domain root - not used: it would also cover the system containers and add noise outside the managed OU. Entries per object class (users, groups, OUs) - not used for now: start broad, measure the volume, then narrow if needed.

**Consequences:** 5137 (created), 5136 (attribute changed), 5141 (deleted) and 5138 (undeleted) are logged for objects under `OU=PAKNAOO`, proven by the same test before and after the change ([Phase 18 validation](../evidence/phase-18-audit-hardening/validation.md), checks 13–16). The events arrive a few seconds late (LL-108). Daily volume not yet measured (Phase 19).

## D-087 - File Share auditing on FS01 only

**Context:** INC005 could not establish who changed the share permission because File Share auditing was off: no 5143 (LL-089). The inventory confirmed that no server audited File Share.

**Decision:** a dedicated GPO, `GPO-SRV-FS01-Audit-FileShare`, linked to `OU=Servers` with security filtering — `FS01$` GpoApply, Authenticated Users GpoRead only — sets one Advanced Audit subcategory: File Share, Success and Failure (5140, 5142, 5143, 5144). User settings disabled. The GroupPolicy module has no cmdlet for Advanced Audit, so the policy is written as `audit.csv` in SYSVOL, with the Advanced Audit client-side extension registered on the GPO and the versions raised in AD and `GPT.INI` together.

**Alternatives considered:** adding File Share to GPO-Audit-Policy, domain-wide - rejected: every SYSVOL and NETLOGON access on DC01 would log 5140. Detailed File Share (5145) - rejected: one event per access check on a file, too noisy for what it adds here.

**Consequences:** on FS01 the Advanced Audit settings of the two GPOs merge: 17 + 1 = 18 subcategories; BK01, in the same OU but outside the filter, keeps 17 (LL-109). A share change now records who changed it and the old and new permissions ([Phase 18 validation](../evidence/phase-18-audit-hardening/validation.md), checks 23–26). Closes the audit gap of INC005.

## D-088 - Deny local and RDP logon for svc-backup

**Context:** open risk of D-080: `svc-backup` is an ordinary domain account. Through Domain Users in the local Users group it held `SeInteractiveLogonRight` on FS01 and BK01. Its logon history showed what the backup actually uses: batch logon (type 4) on FS01 and network logon (type 3) on BK01.

**Decision:** a new GPO, `GPO-CMP-SvcBackup-Deny-Logon`, linked at the domain root, sets `SeDenyInteractiveLogonRight` and `SeDenyRemoteInteractiveLogonRight` for the account's SID. No other GPO sets a Deny logon right, so there is no conflict. Batch and network logon rights are deliberately not touched.

**Alternatives considered:** denying *Access this computer from the network* or *Log on as a batch job* - rejected: either would stop the backup. Linking only to the server OUs - not used: the account has no reason to log on interactively anywhere.

**Consequences:** a local or RDP logon as `svc-backup` fails with 1385 (`0xC000015B`) on every domain machine; in the test, with the correct password, `badPwdCount` stayed 0. The 21:00 backup ran as before, with the batch logon on FS01 and network logons on BK01 ([Phase 18 validation](../evidence/phase-18-audit-hardening/validation.md), checks 27–32). Closes the open risk of D-080.

## D-089 - BK01 as a Tier 0 asset

**Context:** since D-082 BK01 holds DC01's System State, so it is Tier 0. It was in `OU=Servers` with FS01, its owner was the systems administrator `adm-sophie.clarke`, and its LAPS password was encrypted for `GG_IT_SYSADMINS`. The role is not in BK01's local Administrators, so the LAPS password was its only route to BK01.

**Decision:**

- a new group, `GG_T0_ADMINS`, in `OU=Security,OU=Groups,OU=PAKNAOO`, **kept empty**: an account is added only for the duration of a password read;
- a new OU, `OU=Tier0Servers,OU=Computers,OU=PAKNAOO`, protected, with `OWNER RIGHTS` ReadControl on computer objects (as D-070), the LAPS computer self permission and LAPS read permission for `GG_T0_ADMINS` only; no delegation to the `GG_IT_*` roles;
- a new GPO, `GPO-T0-LAPS`, with the settings of GPO-SRV-LAPS (backup to AD, 30 days, 20 characters, complexity 4, encryption, history 6) and `ADPasswordEncryptionPrincipal` = `GG_T0_ADMINS`;
- links on the new OU: GPO-SRV-WinRM-Restriction, GPO-CMP-Inactivity-Lock, GPO-T0-LAPS;
- BK01 moved to the new OU, owner set to Domain Admins, `Reset-LapsPassword` on BK01.

**Alternatives considered:** Domain Admins as the decryptor - rejected: its only member is the built-in Administrator, the account used for daily work, so every Domain Admin session could read the Tier 0 password silently; today a Domain Admin gets *Unauthorized*. A group with one dedicated account - not used: it adds a standing privileged account, while an empty group makes every read visible as 4728/4729. Security filtering inside `OU=Servers` - not used: a separate OU also removes the delegation and LAPS read rights that `GG_IT_SYSADMINS` has on `OU=Servers`.

**Consequences:**

- Break-glass read: add an account to `GG_T0_ADMINS`, `klist purge`, read, remove the account, `Reset-LapsPassword` on BK01.
- **Known limitation (LL-110):** after one read as a member, WKS-001 kept decrypting BK01's password after removal from the group, after a ticket refresh, after a password reset and after a reboot; the same account on DC01 got *Unauthorized*. Later reads from WKS-001 need no membership and leave no 4728/4729. Not a privilege escalation — the Administrator can add itself to the group anyway — but it weakens the audit tripwire for that station. In production the break-glass read would be done from a dedicated Tier 0 administration workstation.
- Account Operators keeps its default `CreateChild`/`DeleteChild` on the new OU; the group is empty and must stay empty.
- Validated in the [Phase 18 validation](../evidence/phase-18-audit-hardening/validation.md), checks 33–44.

## D-090 - Enable the AD Recycle Bin

**Context:** for a deleted OU or account, the only recovery path was a System State restore in DSRM, which rolls the whole directory back (Phase 17, recovery objectives). Forest functional level Windows2025Forest; `tombstoneLifetime` 180.

**Decision:** enable the Recycle Bin Feature.

**Alternatives considered:** keep relying on the System State restore - rejected: slow, all or nothing on a single DC, and up to a week of changes lost at the current schedule (D-084).

**Consequences:** irreversible. It protects only objects deleted after it was enabled. Deleted objects keep their attributes, including group membership, for 180 days (`msDS-deletedObjectLifetime` not set, so it follows `tombstoneLifetime`). A restore with group membership was tested, and restores are audited as 5138 (D-086; [Phase 18 validation](../evidence/phase-18-audit-hardening/validation.md), checks 18–22).

## D-091 - Log both SMB rules to BK01 on FW01

**Context:** the Phase 17 rule `H_DC01` → `H_BK01` 445 logged its passes; the older `H_FS01` → `H_BK01` 445 rule did not.

**Decision:** logging enabled on the FS01 rule as well (Firewall → Rules → SERVERS).

**Alternatives considered:** logging off on both - rejected: backup traffic is low volume, and the log is useful for repositories 2 and 3.

**Consequences:** every new SMB connection to BK01 from FS01 or DC01 appears in Live View with its rule label ([Phase 18 validation](../evidence/phase-18-audit-hardening/validation.md), checks 45–46).

## D-092 - Disable sleep on WKS-001

**Context:** WKS-001 (Balanced plan) went to sleep after 15 minutes idle on AC. A sleeping guest can be suspended by VMware, and the Shared Folder is disabled on suspend (LL-098). Long waits for scheduled jobs are part of this lab (LL-112).

**Decision:** `powercfg /change standby-timeout-ac 0` on WKS-001. Screen off after 5 minutes and the 15-minute machine inactivity lock of GPO-CMP-Inactivity-Lock stay.

**Alternatives considered:** a power GPO for workstations - not used: only the management station needs this.

**Consequences:** a local setting on WKS-001 only, reversible ([Phase 18 validation](../evidence/phase-18-audit-hardening/validation.md), check 52).

## D-070 update (2026-12-12) - Creator entries on the existing computer objects

**Finding:** every non-inherited entry on BK01 and WKS-002 was listed with GUIDs resolved to names. Both carry only the 12 entries of the default security descriptor of a computer object; there is no entry for the accounts that joined them (`adm-sophie.clarke`, `adm-ewan.campbell`) and no unknown SID.

**Validation:** [Phase 18 validation](../evidence/phase-18-audit-hardening/validation.md), checks 10–11.

**Limitation:** those accounts' entries had already been removed with `dsacls /R`, on WKS-002 in Phase 15 and on BK01 in Phase 16 (D-070 update of 2026-12-06), and `/R` removes every entry of the account, including any granted at creation. The check therefore does not show whether a delegated join adds creator entries to a new computer object; the build session's hypothesis that they come only with the machine account quota is not tested. The prediction of 2026-12-06, that future computer objects will carry them, is neither confirmed nor refuted.

**Decision:** no clean-up is needed on the existing computer objects. The remaining exposure on them is ownership, already limited by `OWNER RIGHTS` (D-070); BK01's owner is now Domain Admins (D-089). The next computer object created by a delegated role is to be checked for creator entries.

## D-093 - GG_IT_SYSADMINS as local administrators on member servers in OU=Servers, through Restricted Groups

**Context:** INC010: systems administrators could read FS01's LAPS password (D-063) but could not manage FS01 remotely with their named accounts — `GG_IT_SYSADMINS` was neither in the local Administrators group nor in Remote Management Users, the two groups the WinRM endpoint allows. In practice the role would have used the shared local Administrator account.

**Decision:** a new GPO, `GPO-SRV-Sysadmins-LocalAdmin`, with a Restricted Groups entry that makes `GG_IT_SYSADMINS` a member of `BUILTIN\Administrators` (*Member of*). User settings disabled; linked only to `OU=Servers` (FS01 today), so it is not in effect on `OU=Tier0Servers` (BK01) or `OU=Domain Controllers`. Implemented with [`scripts/19-Set-ServerAdminsGpo.ps1`](../scripts/19-Set-ServerAdminsGpo.ps1), which writes `GptTmpl.inf` (`[Group Membership]`) directly, registers the Security client-side extension, keeps the AD `versionNumber` and the `GPT.INI` version equal and links last — the same file-based method as D-088.

**Why *Member of* and not *Members*:** *Member of* adds the group and removes nothing. *Members* replaces the whole membership of the local group, so a mistake could remove Domain Admins or the local Administrator. Only the `__Memberof` line is written; no `__Members` line.

**Alternatives considered:** Remote Management Users only - rejected: it allows the connection but not administrative work, so most tasks would still fail. Domain Admins for the systems administrators - rejected: far too broad, Tier 0. Continuing with the LAPS local account - rejected: a shared account with no per-person audit trail.

**Consequences:** a compromised systems administrator account controls the member servers in `OU=Servers`. That is the same level as before, because the role already held their LAPS passwords; what changes is the path — a named, audited account instead of a shared password. Tier 0 stays out of scope: `adm-sophie.clarke` is denied on BK01 and DC01. The script refuses the link if `Tier0Servers` were under `OU=Servers` and reports `[!]` if the GPO is in effect on Domain Controllers or `Tier0Servers`. Rollback: remove the link, then `Remove-LocalGroupMember` on each server, because Restricted Groups membership stays after the GPO stops applying. Validated in the [Phase 19 validation](../evidence/phase-19-incidents/validation.md), checks 19–25.

## D-084 update (2026-12-18) - First automatic System State and the catch-up margin

**Finding:** the first System State due under the age rule ran as a catch-up on 2026-12-18 after DC01 started: `due: True` at 08:06:31, `System state backup OK` at 08:42:40 (36 minutes), state file updated, `LastResult 0`. The catalogue holds one version, `12/18/2026-08:06`, with `Application = AD` (`ntds`), FRS (SYSVOL) and Registry; BK01 holds one `WindowsImageBackup\DC01` folder (D-081). After missed 21:30 runs the task started about 8 minutes (2026-12-15) and 3 minutes (2026-12-18) after DC01; BK01 starts about 3 minutes after DC01 (D-083), so on 2026-12-18 the task started only 20 s after BK01 — as in Phase 18 (23 s). The copy to BK01 succeeded every time.

**Validation:** [Phase 19 validation](../evidence/phase-19-incidents/validation.md), checks 26–28.

**Limitation:** the log of version .2 showed *Dhcp Jet Writer* but no NTDS line, so the log is not proof of the backup's content (LL-117). The margin before the copy to BK01 is about 20 s in two of three observed catch-ups; a slower BK01 start could make the copy fail, with the exports kept only on DC01 until the next run.

**Decision:** no change to the task. The content of a System State backup is validated with `wbadmin get items -version:<id>`, not with the task log. Known limitation, mitigation identified, not implemented: a retry of the copy to BK01 in `Start-DC01Backup.ps1`.
