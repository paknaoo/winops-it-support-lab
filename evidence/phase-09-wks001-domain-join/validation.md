# Phase 09 — WKS-001, domain join and RSAT: validation

**Date:** 2026-10-25 · **Hosts:** WKS-001 (Windows 11 Enterprise Evaluation), DC01, FW01

This phase also closes the deferred checks of [Phase 03](../phase-03-routing-rules/validation.md#deferred-checks) and [Phase 08](../phase-08-dhcp-relay/validation.md#deferred-checks). During the build WKS-001 failed to get an address; the fault is documented as [INC002](../../incidents/INC002-apipa-dhcp-relay.md).

## Checks

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | Temporary DC01 snapshot removed before the first join (D-016) | Snapshot Manager and `DC01.vmx` — [screenshot](screenshots/phase09_dc01_no_snapshots.png) | No snapshots; disk `DC01.vmdk` (no delta) | PASS |
| 2 | WKS-001 hardware | VM settings — [screenshot](screenshots/phase09_wks001_vm_hardware.png) | 4 GB RAM, 2 vCPU, NVMe disk, NIC on `winops-users`, TPM present | PASS |
| 3 | Client lease through the relay | `ipconfig /all` — [screenshot](screenshots/phase09_wks001_prejoin_checks.png) | Address in .100–.199, gateway 10.20.10.254, DHCP and DNS server 10.20.20.10, suffix `ad.paknaoo.test` | PASS — 10.20.10.100 |
| 4 | Lease on the server | DC01: `Get-DhcpServerv4Lease` — [screenshot](screenshots/phase09_dc01_dhcp_lease.png) | Active lease for WKS-001's MAC | PASS |
| 5 | DC locator from USERS before the join | `Resolve-DnsName _ldap._tcp.dc._msdcs.ad.paknaoo.test -Type SRV` | `dc01.ad.paknaoo.test`, port 389 | PASS |
| 6 | Routing USERS → SERVERS through FW01 | `tracert -d 10.20.20.10` | Hop 1 10.20.10.254, hop 2 10.20.20.10 | PASS |
| 7 | AD service reachable from USERS | `Test-NetConnection 10.20.20.10 -Port 389` | `TcpTestSucceeded : True` | PASS |
| 8 | Domain membership | `Get-CimInstance Win32_ComputerSystem` — [screenshot](screenshots/phase09_wks001_domain_join.png) | `ad.paknaoo.test`, `PartOfDomain : True` | PASS |
| 9 | Secure channel | `Test-ComputerSecureChannel -Verbose` | True | PASS |
| 10 | DC located by the client | `nltest /dsgetdc:ad.paknaoo.test` | DC01, 10.20.20.10 | PASS |
| 11 | Time from the domain hierarchy (D-014) | `w32tm /query /source`, `/status` | Source DC01 | PASS — stratum 3, source 10.20.20.10 |
| 12 | Client registered in DNS | `Resolve-DnsName wks-001.ad.paknaoo.test`, `Resolve-DnsName 10.20.10.100` | A and PTR | PASS |
| 13 | Computer object in the Workstations OU (D-018) | DC01: `Get-ADComputer WKS-001` — [screenshot](screenshots/phase09_dc01_adcomputer_wks001.png) | `…/PAKNAOO/Computers/Workstations/WKS-001` | PASS |
| 14 | PowerShell Remoting to DC01 | `Test-WSMan dc01`, `Enter-PSSession dc01` — [screenshot](screenshots/phase09_wks001_winrm_dc01.png) | WS-Man responds; remote session on DC01 | PASS |
| 15 | RSAT installed and managing DC01 remotely | `Get-WindowsCapability`, `Get-ADDomain -Server dc01`, `Get-DhcpServerv4Scope -ComputerName dc01`, `Get-GPO -All` — [screenshot](screenshots/phase09_wks001_rsat_remote.png) | AD DS, DNS, DHCP and Group Policy tools installed; answers from DC01 | PASS |
| 16 | Shared Folder set up as designed (D-030) | WKS-001 VM options — [screenshot](screenshots/phase09_wks001_shared_folder.png) | One folder outside the repo, *enabled until next power off or suspend*, not mapped as a network drive | PASS |
| 17 | Evidence transfer | `Copy-Item -FromSession`, then copy to the Shared Folder — [screenshot](screenshots/phase09_wks001_rsat_remote.png) | DC01 transcripts and the WKS-001 transcript on the host | PASS — 7 files |
| 18 | Phase 05 transcript sanitised (LL-013) | `Select-String … -Pattern 'Prompt'` on the copied file | Only the `-Prompt "DSRM password"` label remains | PASS |
| 19 | USERS TEMP-BUILD rule logs matches | FW01 Live View — [screenshot](screenshots/phase09_fw01_liveview_users_temp_build.png) | Entries from 10.20.10.100 labelled `TEMP-BUILD: USERS outbound during build` | PASS — closes Phase 03 check 5 for USERS |

Checks 3 and 5–7 are in one console [screenshot](screenshots/phase09_wks001_prejoin_checks.png); checks 8–12 in [another](screenshots/phase09_wks001_domain_join.png).

**Note on check 1:** `DC01.vmx` still contains `sata0:1.deviceType` and `sata0:1.fileName` entries for the installation ISO, but no `sata0:1.present` entry, and the VM's device list shows no CD/DVD drive. The drive removed in Phase 04 is not attached; the lines are leftovers.

**Note on check 2:** VMware time synchronisation on WKS-001 is disabled in the same way as on DC01 (D-015); the VM options show *Time sync off*. `WKS-001.vmx` is not published because the VM is encrypted for its vTPM and the file contains key material (D-027).

**Note on check 8:** the first `Add-Computer` attempt, run as the local account, failed with *Access is denied*. The join succeeded on a later attempt with the same domain credentials; the successful command is not in the transcript.

**Note on check 19:** the screenshot shows each routed packet twice: once inbound on USERS, matched by the TEMP-BUILD rule, and once outbound on SERVERS, matched by OPNsense's default *let out anything from firewall host itself* rule, which also covers forwarded traffic leaving an interface.

## Output

Before the join (from the WKS-001 transcript; prompts shortened):

```text
PS> ipconfig /all
   Host Name . . . . . . . . . . . . : DESKTOP-LCITEOB
   Connection-specific DNS Suffix  . : ad.paknaoo.test
   Physical Address. . . . . . . . . : 00-50-56-3A-15-9C
   DHCP Enabled. . . . . . . . . . . : Yes
   IPv4 Address. . . . . . . . . . . : 10.20.10.100(Preferred)
   Subnet Mask . . . . . . . . . . . : 255.255.255.0
   Lease Obtained. . . . . . . . . . : 25 October 2026 12:25:26
   Lease Expires . . . . . . . . . . : 02 November 2026 12:25:26
   Default Gateway . . . . . . . . . : 10.20.10.254
   DHCP Server . . . . . . . . . . . : 10.20.20.10
   DNS Servers . . . . . . . . . . . : 10.20.20.10

PS> Test-NetConnection 10.20.20.10 -Port 389
ComputerName     : 10.20.20.10
RemoteAddress    : 10.20.20.10
RemotePort       : 389
InterfaceAlias   : Ethernet0
SourceAddress    : 10.20.10.100
TcpTestSucceeded : True

PS> tracert -d 10.20.20.10
  1    <1 ms    <1 ms    <1 ms  10.20.10.254
  2    <1 ms    <1 ms    <1 ms  10.20.20.10

PS> Resolve-DnsName _ldap._tcp.dc._msdcs.ad.paknaoo.test -Type SRV
Name                                     Type   TTL   Section    NameTarget                     Priority Weight Port
_ldap._tcp.dc._msdcs.ad.paknaoo.test     SRV    600   Answer     dc01.ad.paknaoo.test           0        100    389
```

After the join:

```text
PS> Get-CimInstance Win32_ComputerSystem | Select-Object Name, Domain, PartOfDomain
Name    Domain          PartOfDomain
WKS-001 ad.paknaoo.test         True

PS> Test-ComputerSecureChannel -Verbose
True
VERBOSE: The secure channel between the local computer and the domain ad.paknaoo.test is in good condition.

PS> nltest /dsgetdc:ad.paknaoo.test
           DC: \\DC01.ad.paknaoo.test
      Address: \\10.20.20.10
     Dom Name: ad.paknaoo.test
        Flags: PDC GC DS LDAP KDC TIMESERV GTIMESERV WRITABLE DNS_DC DNS_DOMAIN DNS_FOREST CLOSE_SITE FULL_SECRET WS DS_8 DS_9 DS_10 KEYLIST DS_13
The command completed successfully

PS> w32tm /query /source
DC01.ad.paknaoo.test

PS> w32tm /query /status
Stratum: 3 (secondary reference - syncd by (S)NTP)
ReferenceId: 0x0A14140A (source IP:  10.20.20.10)
Source: DC01.ad.paknaoo.test

PS> Resolve-DnsName wks-001.ad.paknaoo.test
WKS-001.ad.paknaoo.test                        A      1200  Question   10.20.10.100

PS> Resolve-DnsName 10.20.10.100
100.10.20.10.in-addr.arpa.     PTR    1200  Question   WKS-001.ad.paknaoo.test
```

DC01:

```text
PS> Get-ADComputer WKS-001 -Properties CanonicalName, OperatingSystem, Created | Select-Object Name, CanonicalName, OperatingSystem, Created
Name    CanonicalName                                      OperatingSystem                 Created
WKS-001 ad.paknaoo.test/PAKNAOO/Computers/Workstations/WKS-001 Windows 11 Enterprise Evaluation 10/25/2026 1:44:08 PM

PS> Get-DhcpServerv4Lease -ScopeId 10.20.10.0 | Select-Object IPAddress, HostName, AddressState
IPAddress    HostName                AddressState
10.20.10.100 WKS-001.ad.paknaoo.test Active
```

Remote management from WKS-001:

```text
PS> Test-WSMan dc01
ProductVendor   : Microsoft Corporation
ProductVersion  : OS: 0.0.0 SP: 0.0 Stack: 3.0

PS> Enter-PSSession -ComputerName dc01
[dc01]: PS> hostname
DC01
[dc01]: PS> Get-Service ADWS, DNS, DHCPServer | Select-Object Name, Status
Name       Status
ADWS       Running
DHCPServer Running
DNS        Running
[dc01]: PS> Exit-PSSession

PS> Get-WindowsCapability -Online -Name 'Rsat.*' | Where-Object State -eq 'Installed' | Select-Object Name, State
Rsat.ActiveDirectory.DS-LDS.Tools~~~~0.0.1.0 Installed
Rsat.DHCP.Tools~~~~0.0.1.0                   Installed
Rsat.Dns.Tools~~~~0.0.1.0                    Installed
Rsat.GroupPolicy.Management.Tools~~~~0.0.1.0 Installed
Rsat.ServerManager.Tools~~~~0.0.1.0          Installed

PS> Get-ADDomain -Server dc01 | Select-Object DNSRoot, PDCEmulator
ad.paknaoo.test DC01.ad.paknaoo.test

PS> Get-DhcpServerv4Scope -ComputerName dc01 | Select-Object ScopeId, Name, State
10.20.10.0 USERS Active

PS> Get-GPO -All -Domain ad.paknaoo.test | Select-Object DisplayName
Default Domain Policy
Default Domain Controllers Policy
```
