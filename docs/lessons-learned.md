# Lessons Learned

Unexpected findings during the build and troubleshooting, and what changed as a result. Design rationale is in [decisions.md](decisions.md).

---

## LL-001 — VMnet numbering is limited to VMnet0–19

**Phase:** 01 · **Date:** 2026-10-11

**What happened:** The plan numbered the lab networks VMnet10/20/30/40 to mirror the third octet of each subnet. VMware Workstation on Windows only provides VMnet0–19, so VMnet20, 30 and 40 do not exist.

**Change:** The segments use VMnet12–15. The link between network and subnet is kept by naming each VMnet (`winops-users` etc.) and recording its subnet in Virtual Network Editor, rather than by the VMnet number.

**Takeaway:** Check platform limits before encoding meaning into identifiers.

## LL-002 — A design decision was based on an unverified platform limitation

**Phase:** 01 · **Date:** 2026-10-11

**What happened:** During the build it was assumed that VMnets cannot be renamed. Based on that assumption, USERS, SERVERS and BACKUP were first designed as VMware LAN Segments, which can be named, and an early version of D-002 was written for that design. The *Rename Network* button in Workstation 25H2 disproved the assumption.

**Change:** D-002 was rewritten before any VM was built: all four segments are named host-only VMnets. No rework of VMs was needed.

**Takeaway:** Verify a platform capability in its own interface or documentation before basing a design decision on it — and record the decision only once the assumption has been checked.

## LL-003 — NIC order in the `.vmx` file does not match `vmxN` order in FreeBSD

**Phase:** 02 · **Date:** 2026-10-14

**What happened:** The five network adapters were added to FW01 as `ethernet0`–`ethernet4` in the order WAN, MGMT, USERS, SERVERS, BACKUP. FreeBSD enumerated them in PCI slot order instead: only WAN kept its expected name (`vmx0`); MGMT came up as `vmx2`, USERS as `vmx3`, SERVERS as `vmx4` and BACKUP as `vmx1`.

**Change:** MAC addresses were recorded for every adapter before first boot and interfaces were assigned in OPNsense by MAC, not by position. The mapping was confirmed with `ifconfig`.

**Takeaway:** Never assume NIC order on a multi-homed VM. Identify interfaces by MAC address; assigning by position would have silently put segments on the wrong interfaces.

## LL-004 — A misleading error message pointed at the wrong field

**Phase:** 02 · **Date:** 2026-10-14

**What happened:** Changing an interface description failed with *"You specified an IPv6 prefix ID that is already in use"*. The description was not the problem: the default IPv6 configuration (Track Interface) used the same prefix ID on several interfaces, and the form validation failed on save.

**Change:** IPv6 Configuration Type was set to None on all interfaces, in line with D-004, after which the description saved.

**Takeaway:** A validation error is raised for the whole form, not necessarily the field being edited. Read the message for what it names, not for what was just changed.

## LL-005 — "Restore web GUI access defaults" is asked per interface

**Phase:** 02 · **Date:** 2026-10-14

**What happened:** The console prompt *Restore web GUI access defaults* appears when setting the IP address of every interface, not only LAN.

**Takeaway:** The setting is global to the web GUI, so answering it once is enough. As a result the GUI currently listens on all interfaces; restricting it to MGMT is planned for Phase 13.

## LL-006 — OPNsense 26.x renamed the NAT menus

**Phase:** 03 · **Date:** 2026-10-15

**What happened:** Guides for earlier OPNsense versions refer to *Outbound NAT* and *Port Forward*. In 26.x these are **Firewall → NAT → Source NAT** and **Destination NAT**.

**Takeaway:** Match guides to the installed version, and look for the concept (source or destination translation) rather than the menu name.

## LL-007 — The Apply button in the 26.x rules view is always visible

**Phase:** 03 · **Date:** 2026-10-15

**What happened:** In the new firewall rules view the Apply button is shown permanently. Unlike in older versions, it does not indicate pending changes.

**Takeaway:** Do not use the Apply button as a signal that a change is still waiting to be applied; check the rule itself.

## LL-008 — The New VM wizard cannot select a custom VMnet

**Phase:** 04 · **Date:** 2026-10-15

**What happened:** The VMware Workstation New Virtual Machine wizard only offers bridged, NAT, host-only and no network. Named VMnets such as `winops-servers` are not listed.

**Change:** The wizard is completed with host-only, and the adapter is switched to the correct VMnet in Customize Hardware before the VM is powered on for the first time.

**Takeaway:** Check the adapter before first boot. Left on host-only, the VM would start in VMnet1 with VMware DHCP, outside the lab and outside the firewall.

## LL-009 — The first Windows Update round on 2 GB RAM takes over an hour

**Phase:** 04 · **Date:** 2026-10-15

**What happened:** Installing updates on a fresh Windows Server 2025 Server Core VM with 2 GB RAM took more than an hour, with long periods of no visible progress in sconfig.

**Change:** Progress was confirmed in Task Manager (opened with Ctrl+Alt+Insert in the VMware console) from the CPU and memory use of TiWorker, and the update was left to finish.

**Takeaway:** On Server Core, check worker activity instead of judging progress from the console. Never interrupt a cumulative update: it can leave the system damaged.

## LL-010 — VMware Tools installer runs with a GUI on Server Core

**Phase:** 04 · **Date:** 2026-10-15

**What happened:** The VMware Tools installer opened in graphical mode on Server Core, despite the absence of Desktop Experience.

**Takeaway:** Server Core can still display some installer windows; a silent install is not required for VMware Tools.

## LL-011 — The TEMP-BUILD log shows traffic the lab did not configure

**Phase:** 04 · **Date:** 2026-10-15

**What happened:** The logged TEMP-BUILD rule on SERVERS recorded, alongside the planned test traffic, NTP queries from DC01 to an external server (the Windows default time source) and NetBIOS name queries to FW01.

**Change:** Both are noted as input for later phases: NTP moves to the configured source in Phase 06, and the restrictive policy in Phase 13 will be written from the observed flows rather than from assumptions.

**Takeaway:** Logging a permissive rule during the build turns it into a traffic baseline. It shows what a host actually does, not what it was configured to do.

## LL-012 — A missing hyphen turns a parameter name into a value

**Phase:** 05 · **Date:** 2026-10-17

**What happened:** `Install-ADDSForest DomainName ...` failed with *"A positional parameter cannot be found that accepts argument 'DomainName'"*. Without the leading `-`, PowerShell treated the parameter name as a positional value.

**Change:** The command was split into shorter lines that are easier to check in the VM console before running.

**Takeaway:** In a console without copy and paste, long one-line commands hide typing errors. Build them in short, readable pieces.

## LL-013 — A password typed as prompt text was exposed

**Phase:** 05 · **Date:** 2026-10-17

**What happened:** In the first promotion attempt the DSRM password was passed as the `-Prompt` argument of `Read-Host`, not typed into the secure input. It was displayed on screen and recorded in the local transcript and a screenshot.

**Change:** The password was treated as compromised and a new DSRM password was set in the successful promotion. The screenshot is excluded from the repository, and the line is removed from the local transcript before the file is used.

**Takeaway:** Secrets are typed only into the `Read-Host -AsSecureString` input, never as a command argument or label. Anything on the command line can end up in a transcript, history or screenshot.

## LL-014 — A failed dcdiag test is not always a fault

**Phase:** 05 · **Date:** 2026-10-17

**What happened:** `dcdiag /q` reported `DC01 failed test DFSREvent` straight after promotion.

**Change:** The DFS Replication log was read instead of acting on the result. The test counts any warning or error from the last 24 hours; the events came from before and during promotion, and SYSVOL had been initialised (event 4602, then 6016 followed by 6018).

**Takeaway:** Understand what a diagnostic test measures before treating its result as a verdict. Check the underlying evidence, and re-run the test once the time window no longer covers the event.

## LL-015 — Promotion leaves DNS root hints enabled

**Phase:** 05 · **Date:** 2026-10-17

**What happened:** Promotion converted DC01's previous DNS server (Unbound on FW01) into a forwarder, but left `UseRootHint` set to True.

**Change:** Root hints were disabled to match the design (D-011).

**Takeaway:** Review the defaults a wizard or promotion leaves behind. A configuration that works is not necessarily the one that was designed.

## LL-016 — A raw transcript was committed to the public repository

**Phase:** 05 · **Date:** 2026-10-17

**What happened:** A host PowerShell transcript was started with a mistyped path in `evidence/` instead of `evidence-raw/`. `.gitignore` only excluded `evidence-raw/`, so `git add evidence` staged the transcript and it was pushed with the phase commit. The file contained the host's computer and account names; a check found no passwords.

**Change:** The file was moved to `evidence-raw/`, removed from the index, and the phase commit was amended and force-pushed, so the file is not in the branch history. `evidence/**/*.txt` was added to `.gitignore`.

**Takeaway:** The secret scan before a commit checks content, not file names. Read the `git status` file list as carefully as the diff, and make `.gitignore` block whole classes of files rather than relying on them being saved in the right folder.

## LL-017 — A new forest's PDC reports stratum 1 from its own hardware clock

**Phase:** 06 · **Date:** 2026-10-20

**What happened:** Before NTP was configured, `w32tm /query /status` on DC01 reported *Stratum: 1 (primary reference - syncd by radio clock)*. The source was in fact `Local CMOS Clock` (ReferenceId `LOCL`): the PDC emulator of a new forest serves its own hardware clock and announces it as a top-level reference. Every domain member would have accepted that time as authoritative.

**Takeaway:** Read the stratum together with the Source and ReferenceId fields. A low stratum on its own says nothing about where the time comes from.

## LL-018 — The .vmx file shows a VM running on snapshot delta disks

**Phase:** 06 · **Date:** 2026-10-20

**What happened:** While editing `DC01.vmx`, `nvme0:0.fileName = "DC01-000002.vmdk"` showed that DC01 was running on a chain of snapshot delta disks, not on its base disk.

**Change:** The old snapshots were consolidated into the base disk, and a single temporary snapshot with an explicit deletion deadline was taken (D-016).

**Takeaway:** A snapshot that has served its purpose turns into a risk (an accidental restore) and a cost (a growing delta disk and slower I/O). Give every snapshot a reason and an end date.

## LL-019 — Understand why a rule exists, not just the rule

**Phase:** 06 · **Date:** 2026-10-20

**What happened:** "Never snapshot a domain controller" is usually stated as an absolute rule. Its technical causes are computer account password divergence with members and USN rollback with several DCs.

**Change:** Checking whether either cause applied showed that a temporary snapshot is safe while DC01 is the only DC and the domain has no members (D-016).

**Takeaway:** Knowing the mechanism behind a rule shows when it applies, and when an exception is safe and how long it stays safe.

## LL-020 — Moving a script onto Server Core without a shared folder

**Phase:** 07 · **Date:** 2026-10-22

**What happened:** DC01 deliberately has no VMware shared folder. The script still had to be copied onto it.

**Change:** The VMware Tools clipboard works on Server Core, and Notepad is available without Desktop Experience. The script was pasted into Notepad on DC01, and the paste was checked by line count (232) and by the end of the file before running it.

**Takeaway:** When copying code by clipboard, verify that the whole file arrived. A truncated script can still run and fail half-way.

## LL-021 — A property given twice to Sort-Object

**Phase:** 07 · **Date:** 2026-10-22

**What happened:** A validation command, `Sort-Object CanonicalName -Property @{...}`, failed with *"A positional parameter cannot be found"*: the property was given both positionally and through `-Property`. `CanonicalName` is also not returned by `Get-ADOrganizationalUnit` unless requested with `-Properties CanonicalName`.

**Takeaway:** Many AD cmdlets return only a default property set. Request extra properties explicitly, and pass each parameter only once.

## LL-022 — "Apply" on the DHCRelay page meant what it said

**Phase:** 08 · **Date:** 2026-10-22

**What happened:** After the relay was saved its status stayed red, and the page showed *After changing settings, please remember to apply them*. The relay only started after **Apply**. In the firewall rules view (LL-007) the Apply button is always shown and says nothing about pending changes; on this page the message meant a real unapplied change.

**Takeaway:** In OPNsense, judge whether a change is live by the service status, not by the presence of an Apply button.

## LL-023 — Reverse zone names are worth reading, not working out

**Phase:** 08 · **Date:** 2026-10-22

**What happened:** A validation command used `10.10.20.in-addr.arpa` and failed with *zone not found* (WIN32 9601). For 10.20.10.0/24 the reversed octets give `10.20.10.in-addr.arpa`, which reads the same as the network because the three octets are symmetrical.

**Takeaway:** Take reverse zone names from `Get-DnsServerZone` rather than reversing octets mentally.

## LL-024 — DHCP security groups on Server Core are created by hand

**Phase:** 08 · **Date:** 2026-10-22

**What happened:** On Server Core the *DHCP Administrators* and *DHCP Users* groups are not created when the role is installed; on Desktop Experience the Server Manager post-install wizard does it.

**Change:** The groups were created with `netsh dhcp add securitygroups`, followed by a restart of the DHCP service.

**Takeaway:** On Server Core, check what a GUI wizard would have done after a role installation and do it explicitly.

## LL-025 — A source restriction blocked DHCP

**Phase:** 09 · **Date:** 2026-10-25

**What happened:** The first client in USERS got an APIPA address. Its DHCP requests, sent from 0.0.0.0, were dropped by the default deny because the only pass rule on USERS allowed sources in USERS net (INC002).

**Change:** A narrow, permanent DHCP rule was added above the TEMP-BUILD rule (D-026).

**Takeaway:** Rule design has to account for protocols that run before a host has an address. Logging the build-time rules from Phase 03 made the cause visible on a single screen.

## LL-026 — A lease "obtained" in 1890

**Phase:** 09 · **Date:** 2026-10-25

**What happened:** During Windows setup, `ipconfig /all` showed *Lease Obtained: Thursday, September 18, 1890*. The same lease on DC01 had correct dates.

**Change:** After the time zone was set to UK time and the lease was renewed, the dates were correct.

**Takeaway:** At that point the workstation's clock and time zone were not yet set (default Pacific time, host synchronisation off). A wrong date on the client is a client clock problem until the server's records say otherwise.

## LL-027 — Commands run in the wrong VM console

**Phase:** 09 · **Date:** 2026-10-25

**What happened:** With several VM consoles open, a block of commands meant for WKS-001 was run on DC01. It was recognisable only afterwards, from the SConfig warning at the top of the window. It created a transcript with a misleading name on DC01, and the Phase 05 transcript was deleted there through a session to itself; a cleaned copy already existed on WKS-001.

**Change:** The first command in every window is now `hostname`. From Phase 09, work runs from one window on WKS-001, and remote sessions show the `[dc01]:` prefix.

**Takeaway:** With several consoles open, confirm where you are before running anything that changes state.

## LL-028 — Variables do not carry over between PowerShell windows

**Phase:** 09 · **Date:** 2026-10-25

**What happened:** `Invoke-Command $s { … }` in a new window, where `$s` was empty, failed with *Cannot validate argument on parameter 'ScriptBlock'. The argument is null*. With positional binding, the null session value had been bound to `-ScriptBlock`, so the error named the wrong parameter.

**Change:** Commands now use named parameters: `Invoke-Command -Session $s -ScriptBlock { … }`.

**Takeaway:** Named parameters make errors point at the real problem. Each PowerShell window has its own variables.

## LL-029 — A secret lives in more than one place

**Phase:** 09 · **Date:** 2026-10-25

**What happened:** The exposed DSRM string from Phase 05 (LL-013) was in the DC01 transcript and also in the PSReadLine history file, `ConsoleHost_history.txt`, which records every command typed.

**Change:** Both were deleted on DC01. The copy of the transcript was cleaned by hand in Notepad on WKS-001 while the WKS-001 transcript was paused, so the string could not be recorded again. A search confirmed that only the `-Prompt "DSRM password"` label remains.

**Takeaway:** When a secret is exposed in a shell, check the transcript, the command history, screenshots and any copies, and make sure the clean-up itself is not being recorded.

## LL-030 — Minor findings from the workstation build

**Phase:** 09 · **Date:** 2026-10-25

- RSAT features install one after another from Windows Update. A partial *Installed* list during installation is not an error.
- PowerShell 5.1 does not rename a file when only the letter case changes (`Phase05_…` → `phase05_…`); renaming through an intermediate name works.
- The `.vmx` file of an encrypted VM contains key material and must never be added to evidence (D-027).

## LL-031 — A setting made in the editor is not necessarily saved in the GPO

**Phase:** 10 · **Date:** 2026-10-27

**What happened:** Validation found two gaps in settings believed to be done: *Audit User Account Management* was missing from GPO-Audit-Policy, so events 4720 and 4740 (needed for INC001) would never have been written; and dropped-packet logging was set only on the Domain profile of GPO-WKS-Firewall, not Private and Public.

**Change:** Both were added and checked again in the effective configuration.

**Takeaway:** `Get-GPOReport` shows only what is actually configured. Check the report and the effective state, not the memory of having clicked through the editor.

## LL-032 — A policy value in the registry is not the same as a working setting

**Phase:** 10 · **Date:** 2026-10-27

**What happened:** The Security log size and PowerShell Script Block Logging were present in the policy registry soon after `gpupdate`, but took effect only later: the Event Log service reads the size when it starts, and PowerShell reads the logging setting when a session starts.

**Change:** Each was proven by its effect — WKS-001's Security log grew past the old 20 MB limit, and event 4104 appeared with the same timestamp as `Get-Date` in a new session — not by the value alone.

**Takeaway:** Prove a setting by what it does. A value in the registry shows that policy was delivered, not that the component has picked it up.

## LL-033 — Different tools report different layers of configuration

**Phase:** 10 · **Date:** 2026-10-27

**What happened:** `Get-WinEvent -ListLog Security` showed the channel's current size while the policy registry already held the new value. `netsh advfirewall show <profile>` without a store shows the local store, not the effective configuration.

**Takeaway:** For GPO-managed firewall settings use `Get-NetFirewallProfile -PolicyStore ActiveStore` and `Get-NetFirewallRule -PolicyStore ActiveStore`. Know which layer — policy, local or effective — a tool is reporting.

## LL-034 — A false negative caused by a missing route

**Phase:** 10 · **Date:** 2026-10-28

**What happened:** The first host-to-DC01 test on port 5985 returned False, but it had gone out through the host's Wi-Fi adapter and home network address: the host had no route to 10.20.20.0/24. The result said nothing about the firewall rule.

**Change:** A temporary route through MGMT was added (D-038), and the test was repeated before and after the GPO.

**Takeaway:** Read a network test result together with `InterfaceAlias` and `SourceAddress`. A negative test only counts if the packet took the intended path.

## LL-035 — Time-boxing a diagnosis

**Phase:** 10 · **Date:** 2026-10-27

**What happened:** WKS-001 writes nothing to `pfirewall.log`, although the effective configuration, active profile and folder permissions are correct. Two attempts to fix it failed.

**Change:** The issue was recorded as open with what was ruled out, and the control itself was proven from another source (WFP event 5152).

**Takeaway:** A security control and the evidence of that control are separate things. When one source of evidence fails, prove the control another way and come back to the log with a fresh angle.

## LL-036 — auditpol over Invoke-Command with a list of categories

**Phase:** 10 · **Date:** 2026-10-27

**What happened:** `auditpol /get /category:"Account Logon","Logon/Logoff","Account Management"` worked locally but failed remotely through `Invoke-Command` with *Error 0x00000057 — The parameter is incorrect*.

**Change:** Remotely, `auditpol /get /category:*` was used.

**Takeaway:** Quoting for native commands changes when they run inside a remote script block. Prefer arguments without nested quotes in remote calls.

## LL-037 — A wide Block rule gives narrow access

**Phase:** 10 · **Date:** 2026-10-28

**What happened:** Restricting WinRM with an Allow rule for one address would have changed nothing, because the built-in local rule already allows any address and GPO rules are added to local rules.

**Change:** The restriction was built as a Block rule covering every IPv4 address except WKS-001 (D-035).

**Takeaway:** When local and GPO firewall rules combine, a GPO Allow cannot narrow a local Allow, but a Block overrides it. Know the precedence before designing the rule.

## LL-038 — A per-session Shared Folder has to be enabled every session

**Phase:** 10 · **Date:** 2026-10-28

**What happened:** The Shared Folder on WKS-001 is set to *Enabled until next power off or suspend* (D-030). In a new session, copying evidence to it failed with the misleading *The filename, directory name, or volume label syntax is incorrect*.

**Takeaway:** That error means the share is not enabled. This is the intended behaviour; enable the share in the VM settings at the start of an evidence transfer.

## LL-039 — Two configuration mechanisms, one registry key

**Phase:** 10 · **Date:** 2026-10-29

**What happened:** The legacy firewall Administrative Templates and Windows Firewall with Advanced Security write to the same values under `…\Policies\Microsoft\WindowsFirewall`. Removing the legacy *Allow logging* setting deleted the whole Domain-profile logging key and returned the profile to its defaults. Removing *Protect all network connections* also removed the GPO's *Firewall state: On* for that profile.

**Change:** Firewall settings are now made only in Advanced Security (D-039).

Once the Domain profile was configured in Advanced Security, the GPO report showed the legacy settings as *Enabled* again: they display the same values.

**Takeaway:** One setting, one tool. When two mechanisms share storage, removing one can silently undo what looked like the other's work, and the report cannot tell you which tool set a value.

## LL-040 — A test that cannot show what it is meant to show

**Phase:** 10 · **Date:** 2026-10-29

**What happened:** Every drop test in Phase 10 targeted ports with no listener. Those drops appear as WFP 5152 events but are not written to `pfirewall.log`, so the empty log was investigated for two days as a configuration fault. A drop to port 445, which has a listener, was logged at once.

**Change:** Firewall drop tests now use a port with a listener.

**Takeaway:** Before diagnosing the configuration, check that the test is able to produce the expected result at all.

## LL-041 — An effect is not its source

**Phase:** 10 · **Date:** 2026-10-29

**What happened:** A successful ping did not by itself prove that the GPO rule admitted it. Listing the enabled inbound rules with their `PolicyStoreSourceType` showed which rule did — and the same method found local rules opening TCP 135 and 7680.

**Takeaway:** To prove which control produced a result, list the candidates and their sources, not just the outcome.

## LL-042 — The GPO HTML report is not an exact record of every field

**Phase:** 10 · **Date:** 2026-10-29

**What happened:** The report showed *Security: Require authentication* for the ICMP rule, while the rule in the GPO's own store had `Authentication : NotRequired`. The documentation review had treated the report line as a likely misconfiguration.

**Takeaway:** When the report and the expected setting disagree, read the setting from its store, for example `Get-NetFirewallRule -PolicyStore "<domain>\<GPO>"`, before changing anything.

## LL-043 — Reviewing the evidence finds what validation missed

**Phase:** 10 · **Date:** 2026-10-29

**What happened:** Both firewall leads — the duplicated legacy settings and the ICMP rule's security field — came from reading the GPO reports while writing the documentation, not from the validation run during the build. One lead was right, one was wrong, and both were settled by checking the system.

**Takeaway:** Writing up evidence is a second review. Treat its findings as hypotheses to test, not as conclusions.

## LL-044 — The New VM wizard cannot add a second disk

**Phase:** 11 · **Date:** 2026-10-29

**What happened:** In the wizard's *Customize Hardware*, the *Add* list does not include a hard disk.

**Change:** The data disk was added after the wizard finished, through *VM → Settings → Add*.

**Takeaway:** Plan multi-disk VMs as two steps: create the VM, then add disks before first boot.

## LL-045 — Memory makes a large difference to the first Windows Update

**Phase:** 11 · **Date:** 2026-10-29

**What happened:** The first update round on a fresh Server 2025 took about 35 minutes on FS01 with memory raised temporarily to 12 GB, compared with over an hour on DC01 with 2 GB (LL-009). The comparison is rough — different update sets at a different time — but the difference was clear.

**Change:** Memory was set back to 2 GB after the updates and confirmed before any further configuration.

**Takeaway:** For the first patch round of a new VM, temporarily raising memory saves time. Return it to the target size before the server is configured, so the server is validated as it will run.

## LL-046 — A wrong prediction of a test result

**Phase:** 11 · **Date:** 2026-10-29

**What happened:** The plan expected ping from DC01 to FS01 to succeed and WinRM to fail, so that the result would separate the WinRM block from a general block. Windows Server does not allow inbound ICMP echo by default, so ping failed as well and the test no longer separated the two.

**Change:** The negative test was backed by the list of rules on port 5985 (local Allow-any plus the GPO Block) and by WFP 5152 events for that port.

**Takeaway:** Check what the target allows by default before relying on one result to explain another.

## LL-047 — Choose a disk by its state, not by its number

**Phase:** 11 · **Date:** 2026-10-29

**What happened:** The data disk had to be initialised and formatted on a server with two disks.

**Change:** The command selected the disk with `Where-Object PartitionStyle -eq 'RAW'`, not by disk number.

**Takeaway:** Selecting by state makes it impossible to format the system disk by a wrong number.

## LL-048 — Test-NetConnection output over Invoke-Command

**Phase:** 11 · **Date:** 2026-10-29

**What happened:** Run through `Invoke-Command`, `Test-NetConnection` showed `SourceAddress` as a serialised `MSFT_NetIPAddress` object instead of an address.

**Takeaway:** Some properties do not serialise well in a remote session. The test result is unaffected; select the specific value (for example `SourceAddress.IPAddress`) inside the script block if it is needed.

## LL-049 — Access-Based Enumeration hides "access denied"

**Phase:** 12 · **Date:** 2026-10-30

**What happened:** With ABE on, a user without access to a department folder never saw an access-denied message. PowerShell reported `Cannot find path … because it does not exist`, Explorer showed `0x80004005 Unspecified error` and offered network diagnostics, and `dir` printed `Directory of \\FS01\Departments` — the parent folder — and `File Not Found`. Only with ABE off did Explorer say *You do not have permission*. Even then `dir` still printed `File Not Found`, but for `Directory of \\FS01\Departments\Finance`: the folder was visible, its contents were not.

**Change:** The control test with ABE off was added to the validation (check 20). D-046 records the help desk consequence.

**Takeaway:** On a share with ABE, "the folder has gone" or "network error" is a permissions question first: check the user's groups before the network. With `dir`, the `Directory of` line shows whether the folder itself is visible.

## LL-050 — Share settings do not change existing SMB sessions

**Phase:** 12 · **Date:** 2026-10-30

**What happened:** After ABE was turned off for the control test, Liam's first listing still hid the folders. He had an open connection to the share through the `T:` mapping, and the old behaviour stayed in effect for that connection.

**Change:** Liam logged off and on again. The new connection showed all six folders.

**Takeaway:** When testing a change to a share's configuration, end the client's SMB session first (log off, or remove the mapping and connection) — otherwise the test measures the old configuration.

## LL-051 — Windows 11 and Windows Server have different execution policies

**Phase:** 12 · **Date:** 2026-10-30

**What happened:** The group script was refused on WKS-001 with *running scripts is disabled on this system*. Windows 11 defaults to Restricted; Windows Server defaults to RemoteSigned, which is why the Phase 07 script ran on DC01 without a change.

**Change:** The execution policy was set to Bypass for the current process only, and the scripts were unblocked (D-048).

**Takeaway:** Moving administration from a server to a client workstation changes the defaults. Check `Get-ExecutionPolicy -List` before the first script, and make the permanent setting by policy, not by hand.

## LL-052 — The planned evidence could not exist

**Phase:** 12 · **Date:** 2026-10-30

**What happened:** The plan expected an "access denied" screenshot for a Sales user opening Finance. With ABE on, that message cannot appear (LL-049).

**Change:** A control test was run with ABE off for a moment and a new logon. It gave a stronger result: the same request with and without ABE, showing that NTFS refuses the access and ABE only hides it.

**Takeaway:** When the expected evidence does not appear, find out why before replacing it. A control test that changes one variable proves more than the original screenshot would have.

## LL-053 — Check which session a window belongs to

**Phase:** 12 · **Date:** 2026-10-30

**What happened:** With several user sessions and windows open, the command to restore ABE on FS01 was run in Liam's window instead of the administrator's. WinRM refused it with `Access is denied`.

**Change:** ABE was then restored from the administrator's session (check 21). The refusal was kept as extra evidence that a standard user cannot manage FS01 even from WKS-001's address (check 23).

**Takeaway:** LL-027 applies to identity as well as to machines: with several user sessions open, the first command in a window is `whoami`, just as it is `hostname` with several consoles.

## LL-054 — Ambiguous group search in item-level targeting

**Phase:** 12 · **Date:** 2026-10-30

**What happened:** In the item-level targeting editor, the search for `GG_IT` also returned `GG_IT_HELPDESK`. The correct group was chosen. The wrong one would have given the help desk the IT department's drive — the kind of fault planned as INC004 and INC007.

**Change:** The targeting of all seven drive maps was checked from the GPO's XML report, which lists the group name for each item (check 11).

**Takeaway:** Verify targeting from the report data, not from the editor. A name that is a prefix of another name is easy to pick wrongly and hard to spot in the interface.

## LL-055 — Mixed output types over Invoke-Command

**Phase:** 12 · **Date:** 2026-10-30

**What happened:** A remote script block that returned a string (`FolderEnumerationMode`) followed by custom objects (file and owner) was formatted as one table, and the objects appeared empty.

**Change:** The query was repeated returning formatted text only.

**Takeaway:** When collecting evidence remotely, return one type of object per command, or return finished text.

## LL-056 — Inventory the traffic before writing the rules

**Phase:** 13 · **Date:** 2026-10-31

**What happened:** With logging turned on for the TEMP-BUILD rules, the Live View showed WKS-001 connecting to DC01 on TCP 9389 — Active Directory Web Services, used by the ActiveDirectory module and RSAT. Port 9389 was not on the planned list of flows.

**Change:** 9389 was added to the `P_ADMIN` alias, which only WKS-001 may use (D-051).

**Takeaway:** A port list from memory misses things. Let the allow-all rule log for a while, read what really flows, then write the explicit rules — otherwise the first sign of a missing port is a broken tool after the cutover.

## LL-057 — Destination port fields in the OPNsense rule editor

**Phase:** 13 · **Date:** 2026-10-31

**What happened:** In the rule editor, the destination port could not be typed as 67 until *Single port or range* was chosen from the drop-down list first.

**Takeaway:** In OPNsense, a port that is neither a named service nor an alias is entered by first choosing *Single port or range*.

## LL-058 — The missing-route trap again, this time from missing rights

**Phase:** 13 · **Date:** 2026-10-31

**What happened:** The negative test from the host to DC01 was first run in a PowerShell window without administrator rights. `New-NetRoute` failed with *Access is denied*, the test went out through the host's Wi-Fi as in LL-034, and its result said nothing about the firewall.

**Change:** The test was repeated as administrator, with `Find-NetRoute` confirming the path through VMnet15 before the test, and the route removed afterwards (D-038).

**Takeaway:** Before a negative test, prove the path: `Find-NetRoute` or `tracert`, then check `InterfaceAlias` and `SourceAddress` in the result. A failed setup command earlier in the window invalidates everything after it.

## LL-059 — Existing connections survive a firewall rule change

**Phase:** 13 · **Date:** 2026-10-31

**What happened:** After the TEMP-BUILD rules were disabled, connections opened under them kept working, because pf keeps the state of established connections.

**Change:** The tests after the cutover opened new connections (new sessions, new SSH logins, new web requests).

**Takeaway:** A test after a rule change proves nothing if it reuses an existing connection. In production, rule cutovers belong in a maintenance window: some sessions keep running on old state and others break, and which is which is hard to predict.

## LL-060 — Read the TCP flags of a blocked packet

**Phase:** 13 · **Date:** 2026-10-31

**What happened:** The Live View showed occasional blocked TCP packets from WKS-001 to Microsoft addresses on port 443, although HTTPS worked. The rule details showed `tcpflags RA` (reset and acknowledge), not `S` (a new connection).

**Change:** The packets were recorded as noise: late packets of connections whose state had already closed. The guess that deleting the TEMP-BUILD rules had cleared the states was not confirmed and is not recorded as the cause.

**Takeaway:** In the Live View details (ⓘ → `tcpflags`), a blocked `S` means a rule is missing; a blocked `RA`, `A`, `PA` or `FA` is a packet outside any state and usually harmless.

## LL-061 — An empty log does not prove that traffic passed

**Phase:** 13 · **Date:** 2026-10-31

**What happened:** Pass rules do not log (D-050). With the Live View filtered on a flow, "no block" and "no traffic at all" look the same.

**Change:** Every allowed flow was proven by a functional test from the client (checks 12–23).

**Takeaway:** The firewall log proves what was refused. What was allowed is proven by using it.

## LL-062 — Copy-Item to a folder that does not exist creates a file

**Phase:** 13 · **Date:** 2026-10-31

**What happened:** On WKS-001 the Shared Folder is `\\vmware-host\Shared Folders\LabExchange\` (the host's `D:\LabExchange\winops`). Copying evidence to `…\LabExchange\winops` — a subfolder that does not exist inside the share — created a **file** named `winops`, and each later copy overwrote it. Three copies went into the same file before `Get-ChildItem` showed the problem.

**Change:** The wrong file was deleted and the evidence copied again to the share's root.

**Takeaway:** `Copy-Item` treats a missing destination folder as a file name. Check the target with `Test-Path -PathType Container` before copying, and list the destination afterwards.

## LL-063 — A hung gpupdate is read in the Group Policy log before the network is blamed

**Phase:** 13 · **Date:** 2026-10-31

**What happened:** Right after the firewall clean-up, `gpupdate /force` on WKS-001 hung on computer policy for 600 seconds. The firewall was the obvious suspect, but the Group Policy Operational log showed that computer policy processing never started (no event 4004 after the request), while user policy in the same run reached DC01 in under a second (INC008).

**Change:** The network path was cleared by that evidence and the Live View, not by changing rules. A restart of WKS-001 fixed the symptom.

**Takeaway:** For a hung `gpupdate`, read `Microsoft-Windows-GroupPolicy/Operational` first: event 5321 shows who asked for the refresh, 4004/8004 and 4005/8005 show whether computer and user processing started and finished, and 4016/5016 and 4017/5017 show each extension and system call. Test the network with another process that uses the same path before changing the firewall.

## LL-064 — A DHCP server on a single DC can start unauthorised

**Phase:** 14 · **Date:** 2026-11-25

**What happened:** After a lab start, the DHCP Server on DC01 checked its authorisation in AD ten seconds after it started, before AD DS could answer. It logged 1059 and 1046 and ignored every client until its next check an hour later (1044). WKS-001 stayed on APIPA ([INC012](../incidents/INC012-dhcp-server-not-authorised-at-boot.md)).

**Change:** The service now starts delayed (D-058).

**Takeaway:** When one server holds AD DS and a service that depends on it, the order in which its own services start matters as much as the order of the machines. After a restart, check the DHCP server's System log for 1044 before blaming the network.

## LL-065 — A prediction about the lease was wrong

**Phase:** 14 · **Date:** 2026-12-01

**What happened:** WKS-001 held a lease valid until 3 December, so the expectation was that it would keep its address even if DHCP did not answer at start-up. It came up on APIPA.

**Change:** The result, not the expectation, was recorded; the client's behaviour was not investigated further.

**Takeaway:** Write the prediction down before the test and compare. A wrong prediction is a finding, not something to explain away.

## LL-066 — The OPNsense shell is csh

**Phase:** 14 · **Date:** 2026-11-25

**What happened:** Collecting FW01 logs, shell commands written in sh style failed: the root shell on OPNsense is csh, where variables are set with `set name=value`, and `#` does not start a comment at the interactive prompt. A FW01 command was also typed once into a Windows prompt.

**Takeaway:** Commands for FW01 belong in the SSH session, written for csh. Check the prompt before pasting.

## LL-067 — A grep for DHCP ports caught FW01's own DHCP client

**Phase:** 14 · **Date:** 2026-11-25

**What happened:** Searching the FW01 filter log for port 67 also returned FW01's own DHCP traffic on the WAN interface (`vmx0`), where it is a DHCP client of VMware NAT.

**Change:** The search was limited to the USERS interface, `vmx3`.

**Takeaway:** Filter firewall logs by interface as well as by port.

## LL-068 — No line in the DHCP log does not mean no request arrived

**Phase:** 14 · **Date:** 2026-11-25

**What happened:** The DHCP audit log on DC01 had no entries for the 48 requests the relay forwarded, and `Get-DhcpServerv4Statistics` counted one Discover since the server started. An unauthorised server ignores requests without logging them.

**Change:** The relay log on FW01 and the server's System log were used instead.

**Takeaway:** The DHCP audit log records what the server did, not what it received. To prove that requests reached the server, use the relay log or a capture.

## LL-069 — The DHCP audit log is locked by the service

**Phase:** 14 · **Date:** 2026-11-25

**What happened:** `Copy-Item -FromSession` of `DhcpSrvLog-Wed.log` from DC01 failed: *the process cannot access the file because it is being used by another process*.

**Change:** The file was read with `Get-Content` inside `Invoke-Command` and written locally.

**Takeaway:** Log files held open by a service can usually still be read; read them rather than copy them.

## LL-070 — The transcript ran in another window

**Phase:** 14 · **Date:** 2026-11-25

**What happened:** The first transcript of the incident day missed part of the work, because the commands were typed in a different PowerShell window from the one recording — the situation of LL-053 again.

**Change:** A second transcript collected the key evidence again.

**Takeaway:** Start the transcript in the window that will be used, and check with `whoami; hostname` that it is that window.

## LL-071 — Stop-Computer -ComputerName uses RPC in Windows PowerShell 5.1

**Phase:** 14 · **Date:** 2026-12-01

**What happened:** `Stop-Computer -ComputerName` from WKS-001 did not work. In Windows PowerShell 5.1 it uses DCOM/RPC (WMI), which the lab's firewall policy blocks by design.

**Change:** `Invoke-Command -ComputerName <server> { Stop-Computer -Force }` over WinRM.

**Takeaway:** In a WinRM-only design, run remote commands inside `Invoke-Command`, not through cmdlets with their own `-ComputerName` transport.

## LL-072 — One GUID, two names

**Phase:** 14 · **Date:** 2026-12-01

**What happened:** `dsacls` showed the delegated write of `member` as *Add/Remove self as member* — which would be a much smaller right — and the validated write to the DNS host name as *DNS Host Name Attributes*. Both are display names chosen by the tool for the same GUIDs.

**Change:** The entries were checked with `Get-Acl` and the GUID (`bf9679c0-…` is the `member` attribute), and proven with a functional test: the help desk added another user to `GG_FINANCE`.

**Takeaway:** For AD permissions, trust the GUID and a functional test over a tool's display name.

## LL-073 — A password set once without confirmation cannot be checked

**Phase:** 14 · **Date:** 2026-12-01

**What happened:** `adm-sophie.clarke` was locked out after five failed logons ([INC001](../incidents/INC001-locked-account.md)). Her password had been set with a single `Read-Host -AsSecureString`, so whether the mistake was made at the reset or at logon could not be told.

**Change:** The new password was entered twice and compared before it was applied.

**Takeaway:** When setting a password for someone else, always confirm it. Five attempts against an unknown typo end in a lockout.

## LL-074 — Not every msLAPS attribute is confidential

**Phase:** 14 · **Date:** 2026-12-01

**What happened:** As help desk, `msLAPS-PasswordExpirationTime` was visible on FS01 too; only `msLAPS-EncryptedPassword` was hidden.

**Takeaway:** The expiry time is readable by any authenticated user. Test LAPS permissions on the attribute that holds the secret, not on the first `msLAPS-*` attribute at hand.

## LL-075 — Windows LAPS refuses silently

**Phase:** 14 · **Date:** 2026-12-01

**What happened:** As help desk, `Get-LapsADPassword -Identity FS01` inside `try … catch` returned nothing and raised no error. Without read permission the attribute is simply not there.

**Takeaway:** As with Access-Based Enumeration (LL-049), "nothing" is the answer for no access. A LAPS call that returns nothing is a permissions question first.

## LL-076 — Files from the Shared Folder carry no mark of the web

**Phase:** 14 · **Date:** 2026-12-02

**What happened:** A script copied through the VMware Shared Folder had no `Zone.Identifier` stream, so RemoteSigned treated it as local and ran it. The first execution policy test proved nothing.

**Change:** The test was repeated with `ZoneId=3` written to the stream by hand.

**Takeaway:** Check the precondition of a negative test: `Get-Item <file> -Stream Zone.Identifier` before testing RemoteSigned.

## LL-077 — CREATOR OWNER leaves an explicit entry behind

**Phase:** 14 · **Date:** 2026-12-02

**What happened:** A test folder on FS01 showed that a new folder under a parent with `CREATOR OWNER` gets an explicit entry for its owner, and that protecting the parent's ACL afterwards does not remove it. This explained the Phase 12 open issue.

**Change:** The entry was removed from the share folders (D-068); the share script is to set `D:\Shares`' ACL before creating children.

**Takeaway:** Set the parent's ACL first, then create the children. Reproduce an unexplained ACL entry in a test folder before changing the real ones.

## LL-078 — A refused operation can give a misleading message

**Phase:** 14 · **Date:** 2026-12-01

**What happened:** The help desk's attempt to create a computer in `OU=Servers` failed with *A required attribute is missing*, not with an access error. No object was created.

**Takeaway:** Record the message as it is and check the outcome; do not invent the reason behind a misleading error. Here the outcome — no object — is what proves the delegation.

## LL-079 — "Access is denied" during a join came from the local session

**Phase:** 15 · **Date:** 2026-12-04

**What happened:** The first `Add-Computer` on WKS-002 as `adm-ewan.campbell` failed with *Access is denied*. The obvious suspect was the new delegation. But no `WKS-002` object existed, DC01 had no 4741, 4771 or 4625 events, the account's `badPwdCount` was 0, and `NetSetup.LOG` had no entry for the attempt. The request had never reached the domain controller: the PowerShell window was not elevated.

**Change:** The join was repeated from an elevated window and succeeded (D-071).

**Takeaway:** Before blaming AD permissions for a failed join, check whether the request reached the DC — `NetSetup.LOG` on the client and the DC's Security log. No trace means a local cause.

## LL-080 — A generated VMware MAC can change

**Phase:** 15 · **Date:** 2026-12-04

**What happened:** WKS-002 got a generated MAC (`00:0C:29:…`), unlike every other lab VM. A DHCP reservation was created for it before this was noticed.

**Change:** A static `00:50:56` address was set with *Generate*, and the reservation re-created (D-069).

**Takeaway:** Check `addressType` in the `.vmx` of every new VM before creating a reservation. `00:0C:29` is generated and can change; the *Generate* button writes a static address.

## LL-081 — An idempotent old script succeeds without complaint

**Phase:** 15 · **Date:** 2026-12-03

**What happened:** The first run of the fixed share script used the old copy still in the exchange folder. It finished without errors, because it only re-applied the same rules. The old section order in the output gave it away.

**Change:** The new version was copied, identified with `Select-String` on a function name, and run again.

**Takeaway:** Confirm which version of a script is about to run — a known string, a hash or the date — before running it. A rerun of an idempotent script proves nothing about a fix.

## LL-082 — Cached logons and fresh tickets show different group membership

**Phase:** 15 · **Date:** 2026-12-04

**What happened:** In INC007, Liam's logon after he was added to `GG_FINANCE` was a cached logon (Logon Type 11). `whoami /groups` and the drive mappings showed his old groups, yet FS01 let him into Finance, because the Kerberos tickets fetched at that logon carried the new group.

**Takeaway:** With fast logon optimisation, the local view (`whoami /groups`, `T:`) and the network view (what the file server allows) can disagree for one logon. Check both, and check the logon type in event 4624.

## LL-083 — Removing a group did not end access; closing the session did

**Phase:** 15 · **Date:** 2026-12-04

**What happened:** After Liam was removed from `GG_FINANCE`, he could still read Finance eight minutes later in the same session. The prediction was that, after his SMB session was closed, the old Kerberos ticket would let the client reconnect with the old access. It did not: access ended when the session was closed.

**Change:** The result, not the prediction, is recorded; the mechanism was not investigated. D-072 describes the revocation steps.

**Takeaway:** Test what revocation really does in the environment, and write down the prediction first — it was wrong here, as in LL-046 and LL-065.

## LL-084 — The creator of a computer object owns it

**Phase:** 15 · **Date:** 2026-12-04

**What happened:** After the delegated join, `adm-ewan.campbell` was the owner of WKS-002, and as owner could grant himself rights on it that were never delegated.

**Change:** `OWNER RIGHTS` with Read Control only on the computer OUs (D-070).

**Takeaway:** Delegating object creation also delegates ownership of the objects created. Check the owner after the first delegated join, and restrict owner rights where the delegation is meant to be narrow.

## LL-085 — An empty mS-DS-CreatorSID shows the account was not created through the quota

**Phase:** 15 · **Date:** 2026-12-04

**What happened:** WKS-002's computer object had no `mS-DS-CreatorSID`. That attribute is set only when a computer account is created under the machine account quota; an account created through a delegated right leaves it empty.

**Takeaway:** `mS-DS-CreatorSID` is a quick check of how a computer account was created: set means the quota, empty means delegation or an administrator.

## LL-086 — dsacls writes the reason for a failure to stderr

**Phase:** 15 · **Date:** 2026-12-04

**What happened:** Piped to `Select-Object -Last 3`, a refused `dsacls` showed only *The command failed to complete successfully.* The reason, *Access is denied.*, appeared only with `2>&1`.

**Takeaway:** Capture both streams of native tools in evidence (`2>&1`), or the reason for a failure is lost.

## LL-087 — Clipboard to WKS-002 in a standard user's session

**Phase:** 15 · **Date:** 2026-12-04

**What happened:** Copy and paste from the host into WKS-002 did not work in a standard user's session, even after the VMware Tools user process was started by hand. It worked in the administrator's session.

**Change:** Not resolved in Phase 15; workaround: switch user to the administrator to paste, then back. **Resolved in Phase 16 (2026-12-07):** the VMware clipboard works only in the first interactive session on the VM. Signing out the other sessions (found with `query user`) and signing in again fixed it.

**Takeaway:** Record unresolved annoyances as known gaps rather than working around them silently.

## LL-088 — Switch user rather than sign out when the session is part of the test

**Phase:** 15 · **Date:** 2026-12-04

**What happened:** INC007 depended on Liam's open SMB session and its tickets. Signing out to use another account would have ended exactly the state being tested.

**Takeaway:** When the state of a session is part of the test, use *Switch user*, and note in the evidence which session each command ran in.

## LL-089 — Share permission changes are not audited by default

**Phase:** 15 · **Date:** 2026-12-04

**What happened:** In INC005 the share permission had been changed, but FS01's Security log had no event 5143: the `File Share` audit subcategory is not enabled. The question "who changed it?" had no answer.

**Takeaway:** Decide in advance which changes must be attributable, and check that the audit policy records them before an incident needs it. The decision on file share auditing is part of Phase 18. **Resolved in Phase 18 (2026-12-12):** File Share auditing on FS01 records 5143 with the author and the old and new permissions (D-087).

## LL-090 — CREATOR OWNER leaves an explicit entry that /inheritance:r and /grant:r do not remove

**Phase:** 16 · **Date:** 2026-12-06

**What happened:** The backup folders on BK01 were set with `icacls /inheritance:r /grant:r`, and still carried an extra `BUILTIN\Administrators:(F)`. A test folder showed why: `CREATOR OWNER` on `E:\` gives the folder's owner (Administrators) an explicit `(F)` for that folder only, without `(I)`. `/inheritance:r` removes only `(I)` entries, and `/grant:r` adds an entry with different inheritance flags beside it instead of replacing it. The prediction that `/grant:r` would replace it was wrong. The same mechanism explains D-068.

**Change:** The entry was removed with `/remove:g` before `/grant:r`; the Phase 16 script removes every explicit entry first.

**Takeaway:** On a new folder, check `icacls` for an entry without `(I)` that no command set. Remove it with `/remove:g`, or protect the parent before the folder is created.

## LL-091 — After a domain join the time source switches by itself

**Phase:** 16 · **Date:** 2026-12-06

**What happened:** BK01's clock was fixed before the join with DC01 as a manual peer. After the join `w32tm /query /source` showed `DC01.ad.paknaoo.test` before any further change.

**Takeaway:** A manual peer set before a join does not need undoing; check the source after the join rather than assuming.

## LL-092 — A VM sized for installation starved the host

**Phase:** 16 · **Date:** 2026-12-05

**What happened:** BK01 had about 12 GB of RAM during installation and updates. The host ran out of memory and WKS-001 froze.

**Change:** BK01 now has 2 GB.

**Takeaway:** Shut down the VMs that are not needed during updates, and set a VM's memory back to its working size as soon as installation ends.

## LL-093 — The default Shadow Copies schedule does not fit an evening lab

**Phase:** 16 · **Date:** 2026-12-07

**What happened:** The default Windows schedule for Shadow Copies is 07:00 and 12:00 on weekdays. The lab runs only in the evening, so no copy would ever be taken.

**Change:** Copies at 19:00 and 20:00 (D-078).

**Takeaway:** Schedule maintenance for the hours the system is actually running.

## LL-094 — A scheduled backup to a network share needs a local backup group

**Phase:** 16 · **Date:** 2026-12-07

**What happened:** The Phase 16 plan stated that Windows Server Backup reads files as SYSTEM, so `svc-backup` would need no rights on FS01. That was wrong. `Set-WBPolicy` refused the schedule until the account was in the local Administrators or Backup Operators group on FS01, and the scheduled backup task runs as `svc-backup`, not as SYSTEM.

**Change:** `svc-backup` in local Backup Operators on FS01 (D-080).

**Takeaway:** The account given to Windows Server Backup for a network target is the identity the scheduled backup runs as; protect it accordingly.

## LL-095 — The backup task cannot be started on demand

**Phase:** 16 · **Date:** 2026-12-07

**What happened:** `Start-ScheduledTask` on the Windows Server Backup task returned *The task settings do not allow the task to start on demand*.

**Change:** The scheduled path was tested by adding a schedule time a few minutes ahead, then setting the schedule back to 21:00. `Set-WBSchedule` accepted any minute; the GUI offers only half hours.

**Takeaway:** To test the real scheduled path, schedule it a few minutes ahead rather than starting a different path by hand.

## LL-096 — Get-Date through Invoke-Command does not measure clock offset

**Phase:** 16 · **Date:** 2026-12-07

**What happened:** `Get-Date` run on three servers through `Invoke-Command` showed BK01 7 seconds behind. `w32tm /stripchart` from BK01 to DC01 showed about −0.07 s: the servers had simply answered at different moments.

**Takeaway:** Measure offset with `w32tm /stripchart`, not by comparing timestamps returned by remote commands.

## LL-097 — The Get-Credential dialog can open behind the console

**Phase:** 16 · **Date:** 2026-12-07

**What happened:** In Windows PowerShell 5.1 the `Get-Credential` dialog opened behind the console window and did not take focus; Ctrl+C did not stop the waiting command. Work continued in a second window that appended to the same transcript.

**Change:** Fallback: a second window with `Start-Transcript -Append` to the same file, and `[pscredential]::new(<user>, (Read-Host -AsSecureString 'Password'))`.

**Takeaway:** Keep a console-only way to build a credential; and when two windows write to one transcript, say so in the evidence.

## LL-098 — The VMware Shared Folder disappears after a power-off

**Phase:** 16 · **Date:** 2026-12-05 to 2026-12-07

**What happened:** The Shared Folder used for evidence was set to *Enabled until next power off or suspend*, which matches it disappearing after the VM was powered off.

**Takeaway:** At the start of each session check the Shared Folder with `Test-Path` before relying on it for evidence.

## LL-099 — A new shadow copy is not reachable by @GMT path until Previous Versions lists it

**Phase:** 16 · **Date:** 2026-12-07

**What happened:** A new copy could not be read through `\\FS01\Departments\@GMT-…\path`: five minutes of `False` from `[IO.File]::Exists()`, checked every 30 seconds with no Explorer window open to FS01. Straight after the Previous Versions tab was opened on the file, the same check returned `True`. Seen twice, at 07:05 and at 08:49. A wrong token, a PowerShell-only issue and a share that does not expose snapshots were ruled out by test; the mechanism in SMB was not investigated.

**Takeaway:** For a command-line restore from a shadow copy, open Previous Versions on the file or folder first.

## LL-100 — The Live View "contains" filter matches part of a port number

**Phase:** 16 · **Date:** 2026-12-07

**What happened:** Filtering FW01 Live View for port `137` from BK01 also matched a WinRM connection from WKS-001 with source port `58137`.

**Takeaway:** Read the port column of every row before drawing a conclusion from a filtered log.

## LL-101 — On WKS-001, a local script needs only Unblock-File

**Phase:** 16 · **Date:** 2026-12-07

**What happened:** `Get-ExecutionPolicy -List` on WKS-001 showed `MachinePolicy RemoteSigned`, set by Group Policy (D-065). `Set-ExecutionPolicy -Scope Process Bypass` reported that it is overridden. The Phase 16 script, copied from the host, ran after `Unblock-File`.

**Takeaway:** Under RemoteSigned from Group Policy, unblock a file copied from elsewhere; a process-scope bypass does not override the policy.

## LL-102 — Give Windows Server Backup the network target explicitly in a remote session

**Phase:** 16 · **Date:** 2026-12-07

**What happened:** In a remote session from WKS-001, `Start-WBBackup -Policy (Get-WBPolicy)` failed with *Windows Backup cannot read the backup destination*, and no event was logged. `Get-WBBackupSet` and `Start-WBFileRecovery` with the target given as `New-WBBackupTarget -NetworkPath … -Credential` worked (INC009). `Start-WBBackup` with an explicit target was not tried, so the cause is not proven.

**Takeaway:** In a remote session, pass the network target and its credential explicitly rather than relying on the saved policy.

## LL-103 — A catch-up backup fails if its target starts after the source

**Phase:** 17 · **Date:** 2026-12-09

**What happened:** FS01's Windows Server Backup task (`\Microsoft\Windows\Backup\Microsoft-Windows-WindowsBackup`) has `StartWhenAvailable True`. On 2026-12-09 FS01 started at 08:52:47, the missed 21:00 backup ran at 09:00:03 and failed at 09:00:41 (event 19, `0x80780071` *The remote shared folder does not exist*). BK01 started only at 09:02:02. The status marker was not written; its task last ran on 2026-12-07, which is D-077 working as designed.

**Change:** BK01 now starts before FS01 (D-083). Validated on 2026-12-10.

**Takeaway:** A missed scheduled job that catches up at start-up depends on the start order of everything it needs.

## LL-104 — The WinRM double hop works to a DC, not to member servers

**Phase:** 17 · **Date:** 2026-12-09

**What happened:** In a WinRM session from WKS-001 to DC01, `klist` showed a `krbtgt` ticket with the flags `forwardable forwarded`, and DC01 opened `\\BK01\DCBackup$` as the administrator. Only DC01 has `TrustedForDelegation True`, the default for a domain controller; FS01, BK01, WKS-001 and WKS-002 have `False`. That is consistent with LL-102, where FS01 sessions needed explicit credentials for the network target, but the cause of LL-102 is still not proven.

**Takeaway:** Every administrator who connects to a DC leaves a TGT there. That is acceptable on a Tier 0 server; never give member servers unconstrained delegation.

## LL-105 — Start an outage measurement before the action, with a short timeout

**Phase:** 17 · **Date:** 2026-12-10

**What happened:** The first measurement of the FW01 restore used a `Test-NetConnection` loop. `Test-NetConnection` waits about 20 s before returning `False`, and according to the build session the loop started only after FW01 had already begun to reboot; its figures were unusable. The second measurement used a TCP connect with a 1 s timeout every ~1.5 s, started before *Restore* was clicked: 22 s without traffic.

**Change:** `[Net.Sockets.TcpClient]::new().ConnectAsync(<host>, <port>).Wait(1000)` in a loop.

**Takeaway:** Start the probe before the change, and use a probe whose timeout is shorter than the outage you want to measure.

## LL-106 — A 30-minute clock skew did not break Kerberos for the user

**Phase:** 17 · **Date:** 2026-12-10

**What happened:** With WKS-002 30 minutes ahead (INC011), the user logged on and opened the department share. DC01 logged 4769 with status `0x25` (*clock skew too great*) from WKS-002, and `klist tgt` on WKS-002 showed `TimeSkew -29:59`: the client had measured the skew, and its requests went on to succeed. `MaxClockSkew` was the default 5 minutes. Starting the Windows Time service corrected the clock at once (Kernel-General ID 1 by `svchost.exe`, −1799.96 s; Time-Service ID 35); `w32tm /resync /force` itself returned *no time data was available*.

**Takeaway:** The five-minute tolerance did not show up as a user-facing failure here; the skew is visible on the DC and in the timestamps. To find who changed the time, read the System log, Kernel-General ID 1 (process and change).

## LL-107 — PowerShell pitfalls found while scripting Phase 17

**Phase:** 17 · **Date:** 2026-12-09 to 2026-12-10

**What happened:**

- `Select-String` results returned from `Invoke-Command` display as blank lines; return `.Line` or `.LineNumber`.
- `@($null).Count` is 1: a task with no trigger was counted as having one. Count with `Measure-Object`.
- Objects of different types returned from one remote block are formatted with the first object's columns, so the later ones show blank columns. Return strings or use `Format-List`.
- With `$ErrorActionPreference = 'Stop'` in Windows PowerShell 5.1, any stderr line from a native program such as `wbadmin` stops the script; switch to `Continue` around the call.
- `New-ScheduledTaskTrigger -At` stores a UTC offset in `StartBoundary`.
- The first log filter of `Start-DC01Backup.ps1` dropped `wbadmin` lines such as *The backup of files reported by 'NTDS' is complete.* Version .2 splits captured lines on CR before removing the pure progress lines; tested on sample lines. That `wbadmin` joins lines with CR is a hypothesis; the fix works either way. **Update (Phase 19, 2026-12-18):** the first automatic System State logged by version .2 shows the *Dhcp Jet Writer* line but no NTDS line; whether `wbadmin` printed one is not known. The content is validated with `wbadmin get items` instead (LL-117).

**Change:** `Start-DC01Backup.ps1` version 2026-12-10.2; trigger reset to local time without an offset.

**Takeaway:** Check the output of a remote or scheduled script against a known-good run, not only its exit code.

## LL-108 — Directory Service Changes events arrive a few seconds late

**Phase:** 18 · **Date:** 2026-12-12

**What happened:** The 5136, 5137, 5141 and 5138 events of an operation were written 3–5 seconds after the matching Account Management events (4727, 4728, 4730). In one test all the 51xx events of a sequence several seconds long carried the same timestamp. A query run straight after the operation found none, which first looked like a failed SACL.

**Takeaway:** Wait at least 10 seconds and query again before concluding that a directory change event is missing. The mechanism was not investigated.

## LL-109 — Advanced Audit settings from several GPOs merge per subcategory

**Phase:** 18 · **Date:** 2026-12-12

**What happened:** A second GPO with only File Share added that subcategory on FS01 and kept the 17 from GPO-Audit-Policy: 18 in total. Security filtering kept BK01, in the same OU, at 17.

**Takeaway:** A dedicated Advanced Audit GPO for one server adds to the domain-wide audit policy instead of replacing it; check the result with `auditpol` on the target and on a machine outside the filter.

## LL-110 — Removing an account from the LAPS decryptor group did not stop decryption on a station that had already decrypted

**Phase:** 18 · **Date:** 2026-12-12

**What happened:** On WKS-001, after one successful read as a member of `GG_T0_ADMINS`, `Get-LapsADPassword` kept returning `Success` after removal from the group (4729 logged), after `klist purge` with a new TGT, in a new process, after `Reset-LapsPassword` on BK01 and after a WKS-001 reboot. The same account on DC01, which had never decrypted the password, got `Unauthorized`. Hypothesis, not verified: the client keeps a key it received from the DC and reuses it.

**Takeaway:** Group membership controls who can decrypt for the first time on a station, not whether a station that has already decrypted can do so again. Do break-glass reads from a station reserved for them. Open: whether and when this expires (Phase 19).

## LL-111 — Map event fields by index before parsing them by content

**Phase:** 18 · **Date:** 2026-12-12

**What happened:** Picking the SDDL values out of 5143 with the pattern `^(O:|D:)` also matched the path `D:\AuditTest`, which shifted the old and new values. Listing the properties by index first gave the correct map: 5143 [1] subject, [5] share, [6] path, [13] old SDDL, [14] new SDDL.

**Takeaway:** List an event's properties with their indexes once, then read the fields by index.

## LL-112 — The Windows 11 Balanced plan put WKS-001 to sleep after 15 minutes on AC

**Phase:** 18 · **Date:** 2026-12-12

**What happened:** Found while waiting for the 21:00 backup: the standby timeout on AC was 900 s. A sleeping guest can be suspended by VMware, which disables the Shared Folder (LL-098).

**Change:** sleep disabled on WKS-001 (D-092).

**Takeaway:** Check the power plan of a management station that waits for scheduled jobs. Whether earlier Shared Folder losses were caused by this was not established.

## LL-113 — `Set-DhcpServerv4OptionValue` validates option 006 even when it is given by number

**Phase:** 19 · **Date:** 2026-12-15

**What happened:** To simulate a wrong DNS server (INC003), `Set-DhcpServerv4OptionValue -ReservedIP 10.20.10.101 -OptionId 6 -Value 10.20.20.11` was refused with *10.20.20.11 is not a valid DNS server* (`WIN32 87`) and changed nothing. The address is checked whether it is given with `-DnsServer` or as `-OptionId 6 -Value`. Only `-DnsServer … -Force` skipped the check.

**Takeaway:** The cmdlet protects against typos in option 006, but `-Force` removes that protection; a wrong DNS server can still be set deliberately or by script.

## LL-114 — `-FilterHashtable` on an unreadable log says "No events were found"

**Phase:** 19 · **Date:** 2026-12-15

**What happened:** As `fiona.grant`, `Get-WinEvent -FilterHashtable` on `Microsoft-Windows-GroupPolicy/Operational` returned *No events were found that match the specified selection criteria*, while `Get-WinEvent -LogName` on the same log returned *Attempted to perform an unauthorized operation*.

**Takeaway:** As a standard user, "no events" is not evidence. Confirm that the log is readable first, for example with `-LogName … -MaxEvents 1`.

## LL-115 — "Last time Group Policy was applied" also covers failed processing

**Phase:** 19 · **Date:** 2026-12-15

**What happened:** During INC003, `gpresult /r` showed *Last time Group Policy was applied: 15/12/2026 at 10:40:10*, while the System log has event 1129 (processing failed) at exactly 10:40:10. The GPO list it showed probably came from the previous successful processing; not checked.

**Takeaway:** Check the `gpresult` time against the Group Policy events in the System log (1129, 1501, 1503) before treating it as a successful refresh.

## LL-116 — A user GPO without computer read access fails silently

**Phase:** 19 · **Date:** 2026-12-15

**What happened:** In INC006, after Authenticated Users was removed from a user GPO, `gpupdate` reported success, the System log showed 1503 (*processed successfully*), and `gpresult` listed the GPO as *Not Applied (Unknown Reason)* — although the user was in the group that had Apply. Since MS16-072 the client reads user GPOs in the computer's context, and the computer had no read access. Only `Set-GPPermission` warned, at the moment of the change (KB3163622).

**Takeaway:** When a user GPO shows *Unknown Reason*, check that Authenticated Users or Domain Computers can still read it. Scope a user GPO by giving Apply to the user group and keeping Read for computers.

## LL-117 — Validate System State content in the catalogue, not in the task log

**Phase:** 19 · **Date:** 2026-12-18

**What happened:** The task log of the first automatic System State (version .2 of the script, 2026-12-18) listed the *Dhcp Jet Writer* but no NTDS line; the log of 2026-12-10, written by version .1 with the old filter, listed other writers and no NTDS either. `wbadmin get items -version:12/18/2026-08:06` showed `Application = AD`, `Component = ntds`: the backup contains AD.

**Takeaway:** Prove what a System State backup holds with `wbadmin get versions` and `wbadmin get items -version:<id>`, not with the writer lines that `wbadmin` happens to print.

## LL-118 — A host path on a screenshot was missed until a final OCR audit

**Phase:** 20 · **Date:** 2026-12-18

**What happened:** Before the repository was closed, all text was searched for host data and every screenshot was read with OCR. The text was clean, but one host-side screenshot from Phase 10 (`phase10_host_winrm_after.png`) still showed the host prompt with the host account's user path and the transcript path. The per-phase checks had looked at commands and results, not at the prompt. The image was masked; the unmasked version stays in the commit history from Phase 10 on.

**Change:** prompts shortened to `PS>` and the path replaced on the image; OCR added to the closing audit.

**Takeaway:** Text inside images is text. Before publishing, read screenshots with OCR and search the result with the same patterns as the documents — and shorten the prompt before taking a host screenshot, not afterwards.
