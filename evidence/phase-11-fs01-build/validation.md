# Phase 11 — FS01 build and domain join: validation

**Date:** 2026-10-29 · **Host:** FS01 — Windows Server 2025 Standard Evaluation, Server Core · **Validated from:** WKS-001 over WinRM

## Checks

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | VM hardware | VM settings — [screenshot](screenshots/phase11_fs01_vm_hardware.png) | 2 GB RAM, 2 vCPU, NVMe system disk 60 GB and data disk 40 GB, NIC on `winops-servers` | PASS — see note |
| 2 | Base configuration in sconfig | sconfig, before the join — [screenshot](screenshots/phase11_fs01_sconfig.png) | Computer name FS01, remote management enabled, remote desktop disabled | PASS |
| 3 | Static IP configuration | `Get-NetIPConfiguration` on FS01; `Get-ADComputer … IPv4Address`; DNS A record | 10.20.20.20, gateway 10.20.20.254, DNS 10.20.20.10 | PASS — address confirmed in AD and DNS; gateway and DNS server from the FS01 local transcript |
| 4 | Data volume | `Get-Disk` filtered on `PartitionStyle -eq 'RAW'`, `Get-Volume -DriveLetter D` — [screenshot](screenshots/phase11_fs01_data_volume.png) | D:, label Data, NTFS, about 40 GB, Healthy | PASS — 42 931 843 072 bytes |
| 5 | Computer account pre-staged in the Servers OU | `New-ADComputer -Path "OU=Servers,…"` from WKS-001 | Object created before the join | PASS |
| 6 | Computer object after the join | `Get-ADComputer FS01 -Properties CanonicalName, OperatingSystem, IPv4Address` — [screenshot](screenshots/phase11_fs01_validation_1.png) | `…/PAKNAOO/Computers/Servers/FS01`, Windows Server 2025 | PASS |
| 7 | DNS registration | `Resolve-DnsName fs01.ad.paknaoo.test`, `Resolve-DnsName 10.20.20.20` — [screenshot](screenshots/phase11_fs01_validation_1.png) | A 10.20.20.20 and PTR `FS01.ad.paknaoo.test` | PASS |
| 8 | Domain membership | `Get-CimInstance Win32_ComputerSystem` (over WinRM) — [screenshot](screenshots/phase11_fs01_validation_2.png) | `ad.paknaoo.test`, `PartOfDomain : True` | PASS |
| 9 | Secure channel | `Test-ComputerSecureChannel` | True | PASS |
| 10 | Time from the domain hierarchy | `w32tm /query /source` | DC01 | PASS |
| 11 | Server GPOs only (D-041) | `gpresult /r /scope computer` | GPO-SRV-WinRM-Restriction, Default Domain Policy, GPO-Audit-Policy; no GPO-WKS-* | PASS |
| 12 | WinRM from the allowed source | `Invoke-Command -ComputerName fs01` from WKS-001 | Commands run on FS01 | PASS — checks 8–11 and 14 ran this way |
| 13 | Rules on port 5985 | `Get-NetFirewallRule -PolicyStore ActiveStore` with port and address filters — [screenshot](screenshots/phase11_fs01_winrm_negative_proof.png) | Local Allow rules plus the GPO Block rule | PASS |
| 14 | WinRM from a disallowed source | DC01 → `Test-NetConnection 10.20.20.20 -Port 5985` — [screenshot](screenshots/phase11_fs01_validation_3.png) | `TcpTestSucceeded : False` | PASS |
| 15 | Drop recorded by the FS01 firewall | WFP event 5152 (audit enabled for the test only) — [screenshot](screenshots/phase11_fs01_winrm_negative_proof.png) | Drops from 10.20.20.10 to port 5985 | PASS — 5 events |

**Note on check 1:** the screenshot still shows a CD/DVD drive with the installation ISO, while the build notes say the drive was removed after installation. Either the screenshot was taken before the removal or the drive is still attached; to be confirmed.

**Note on checks 14 and 15:** port 5985 has a listener on FS01 (WinRM), so this drop test meets the rule from LL-040: a refused connection on a listening port, together with the 5152 events, shows the firewall rule at work, not a closed port. Ping from DC01 to FS01 also failed, because Windows Server does not allow inbound ICMP echo by default (LL-046). The proof that WinRM in particular is blocked is the rule list (check 13) and the 5152 events.

**Note on check 14:** `Test-NetConnection` run through `Invoke-Command` shows `SourceAddress` as a serialised `MSFT_NetIPAddress` object instead of an address. This is a display artefact of the remote session and does not affect the result (LL-048).

## Output

From WKS-001 (prompts shortened):

```text
PS> New-ADComputer -Name "FS01" -SamAccountName "FS01" -Path "OU=Servers,OU=Computers,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test" -Description "File server (SMB shares, phase 12)"
PS> Get-ADComputer FS01 -Properties CanonicalName, Description | Select-Object Name, CanonicalName, Enabled, Description
Name CanonicalName                                  Enabled Description
FS01 ad.paknaoo.test/PAKNAOO/Computers/Servers/FS01    True File server (SMB shares, phase 12)

PS> Get-ADComputer FS01 -Properties CanonicalName, OperatingSystem, IPv4Address | Select-Object Name, CanonicalName, OperatingSystem, IPv4Address
Name CanonicalName                                  OperatingSystem                         IPv4Address
FS01 ad.paknaoo.test/PAKNAOO/Computers/Servers/FS01 Windows Server 2025 Standard Evaluation 10.20.20.20

PS> Resolve-DnsName fs01.ad.paknaoo.test
fs01.ad.paknaoo.test                           A      1200  Answer     10.20.20.20
PS> Resolve-DnsName 10.20.20.20
20.20.20.10.in-addr.arpa       PTR    1200  Answer     FS01.ad.paknaoo.test

PS> Invoke-Command -ComputerName fs01 -ScriptBlock {
    hostname
    Get-CimInstance Win32_ComputerSystem | Select-Object Domain, PartOfDomain
    Test-ComputerSecureChannel
    w32tm /query /source
    gpupdate /force | Out-Null
    gpresult /r /scope computer
    Get-NetFirewallRule -PolicyStore ActiveStore -DisplayName 'SRV-WinRM-Block-Except-WKS001' | Select-Object DisplayName, Enabled, Action
    Get-Volume -DriveLetter D | Select-Object DriveLetter, FileSystemLabel, Size, HealthStatus
}
FS01
Domain         : ad.paknaoo.test
PartOfDomain   : True
True
DC01.ad.paknaoo.test
    OS Configuration:            Member Server
    Applied Group Policy Objects
        GPO-SRV-WinRM-Restriction
        Default Domain Policy
        GPO-Audit-Policy
DisplayName    : SRV-WinRM-Block-Except-WKS001
Enabled        : True
Action         : Block
DriveLetter     : D
FileSystemLabel : Data
Size            : 42931843072
HealthStatus    : Healthy

PS> Invoke-Command -ComputerName fs01 -ScriptBlock { …rules on 5985… } | Format-Table Rule, Action, Source, Profile, Remote -AutoSize
Rule                                Action Source      Profile         Remote
SRV-WinRM-Block-Except-WKS001       Block  GroupPolicy Any             0.0.0.0-10.20.10.99,10.20.10.101-255.255.255.255
Windows Remote Management (HTTP-In) Allow  Local       Domain, Private Any
Windows Remote Management (HTTP-In) Allow  Local       Public          LocalSubnet

PS> Invoke-Command -ComputerName dc01 -ScriptBlock { Test-NetConnection 10.20.20.20 -Port 5985 -WarningAction SilentlyContinue | Select-Object RemoteAddress, PingSucceeded, TcpTestSucceeded }
RemoteAddress    : 10.20.20.20
PingSucceeded    : False
TcpTestSucceeded : False

PS> Invoke-Command -ComputerName fs01 -ScriptBlock { …5152 events from 10.20.20.10 to port 5985… }
Time                Source      Port
29/10/2026 12:13:59 10.20.20.10 5985
29/10/2026 12:13:51 10.20.20.10 5985
29/10/2026 12:13:47 10.20.20.10 5985
29/10/2026 12:13:45 10.20.20.10 5985
29/10/2026 12:13:44 10.20.20.10 5985
```

From the FS01 console (local transcript, before the join):

```text
PS> Get-NetIPConfiguration
InterfaceAlias       : Ethernet0
InterfaceDescription : Intel(R) 82574L Gigabit Network Connection
IPv4Address          : 10.20.20.20
IPv4DefaultGateway   : 10.20.20.254
DNSServer            : 10.20.20.10

PS> Get-Disk | Select-Object Number, Size, PartitionStyle
0 64424509440 GPT
1 42949672960 RAW

PS> Get-Disk | Where-Object PartitionStyle -eq 'RAW' | Initialize-Disk -PartitionStyle GPT -PassThru |
    New-Partition -UseMaximumSize -DriveLetter D |
    Format-Volume -FileSystem NTFS -NewFileSystemLabel Data -Confirm:$false
```
