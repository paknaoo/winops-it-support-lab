# Phase 15 — Second workstation WKS-002: validation

**Dates:** 2026-12-03 (share script fix, WKS-002 build), 2026-12-04 (network, join, tests, incidents) · **Validated from:** WKS-001 as `PAKNAOO\Administrator` and as `adm-ewan.campbell` (help desk); WKS-002 as `PAKNAOO\Administrator`, `wksadmin` and `liam.murray` · **Incidents:** [INC005](../../incidents/INC005-share-permission-read-only.md), [INC007](../../incidents/INC007-wrong-group-membership.md)

## Checks

### Share script fix (D-068 update)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | Version of the script | `Select-String … 'Remove-OwnerEntry\|=== Root ==='` on the copy in `C:\Scripts` | New version: `Remove-OwnerEntry` and a `Root` section | PASS — after a first run of the old copy (LL-081) |
| 2 | New script on FS01 | `Invoke-Command -ComputerName FS01 -FilePath C:\Scripts\12-New-FileShares.ps1` | Sections `Root` → `Folders` → `NTFS`; no owner entry on any folder; shares unchanged | PASS — `[=] ACE … no explicit owner entry` ×8, `[=] SHR` ×2 |
| 3 | ACLs after the old version ran | `icacls` on `Company` and `Finance` | No explicit Administrators entry | PASS — re-applying the rules on existing folders does not bring the entry back |

### WKS-002 build and network

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 4 | Virtual hardware | VM settings — [install](screenshots/phase15_wks002_vm_settings.png), [final](screenshots/phase15_wks002_network_adapter.png) | 2 vCPU, 64 GB NVMe, vTPM, NIC on `winops-users`; 4 GB after the updates | PASS — 12 000 MB during installation and updates |
| 5 | Time synchronisation and NIC in the `.vmx` | Selected lines of the `.vmx` — [screenshot](screenshots/phase15_wks002_vmx_timesync.png) | `tools.syncTime` and seven `time.synchronize.*` lines `FALSE`; `custom`, `VMnet12`, `e1000e` | PASS — the file itself is not copied (it holds `encryption.keySafe`) |
| 6 | First network check | `ipconfig /all`, `Resolve-DnsName dc01…`, `Test-NetConnection 10.20.20.10 -Port 389` — [screenshot](screenshots/phase15_wks002_first_ipconfig.png) | DHCP lease, gateway .254, DNS DC01, NetBIOS disabled, LDAP reachable | PASS — 10.20.10.101; `NetBIOS over Tcpip: Disabled` with no workstation-side setting (D-066) |
| 7 | DHCP after the DC01 start | DC01 System log, events 1044/1046/1059 | 1044 only | PASS — 08:51:30, fourth clean start since D-058 |
| 8 | Static MAC | VM settings → Network Adapter → Advanced — [screenshot](screenshots/phase15_wks002_static_mac.png) | `00:50:56:…` set with *Generate* | PASS — `00:50:56:3A:16:02` (was `00:0C:29:DA:EB:31`, D-069) |
| 9 | DHCP reservations | `Get-DhcpServerv4Reservation` | .100 WKS-001, .101 WKS-002 with the static MAC | PASS |

### Domain join by the help desk (D-061, D-071)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 10 | First join attempt | `Add-Computer` as `adm-ewan.campbell` in a non-elevated window | — | FAIL, *Access is denied* — the request never reached DC01: no `WKS-002` object, no 4741/4771/4625 after 09:19, `badPwdCount` 0, no join entry in `NetSetup.LOG` ([screenshot](screenshots/phase15_wks002_netsetup.png)) (LL-079) |
| 11 | Join from an elevated window | `Add-Computer` as `adm-ewan.campbell`, after `Rename-Computer WKS-002` | Joined | PASS |
| 12 | Computer object | `Get-ADComputer WKS-002 -Properties …`; DC01 Security log; DNS | `OU=Workstations`; created by the help desk, not the quota; DNS A and PTR | PASS — `mS-DS-CreatorSID` empty (LL-085), 4741 by `adm-ewan.campbell`; owner `adm-ewan.campbell` |

### Phase 14 controls on a new machine

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 13 | Applied GPOs | `gpresult /scope computer /x` on WKS-002 — [screenshot](screenshots/phase15_wks002_post_join.png); `gpresult /x` on WKS-001 for comparison | The same GPOs as WKS-001 | PASS — Default Domain Policy, GPO-Audit-Policy, GPO-CMP-Inactivity-Lock, GPO-WKS-Firewall, GPO-WKS-LAPS, GPO-WKS-Security-Baseline, plus the empty local policy; WKS-001 lists the same six (event 5312 in its RSoP report, kept in `evidence-raw/`) |
| 14 | Inactivity limit, execution policy, firewall rules | Registry, `Get-ExecutionPolicy -List`, `Get-NetFirewallRule -Name WKS-Block-*` — same screenshot | 900; `RemoteSigned`; three Block rules from Group Policy | PASS |
| 15 | LAPS on WKS-002 | `Microsoft-Windows-LAPS/Operational` — same screenshot | Rotation after the join; no rotation at the next cycle | PASS — 09:40:04 10015 (`0x7A06`) → 10018 → 10020 → 10004; 09:47:00 10016 *does not need to be updated* |
| 16 | Help desk reads WKS-002 | `Get-LapsADPassword -Identity WKS-002` as `adm-ewan.campbell` — [screenshot](screenshots/phase15_laps_wks002_helpdesk.png) | `Success` | PASS — `wksadmin`, `EncryptedPassword`, decryptor `GG_IT_HELPDESK` |

### Workstation to workstation (D-067 end to end)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 17 | TCP 135, WKS-002 → WKS-001 | `Test-NetConnection 10.20.10.100 -Port 135`; `pfirewall.log` on WKS-001 | Blocked by the GPO rule | PASS — `TcpTestSucceeded False`; WKS-001 log: 5 × `DROP TCP … 135` SYN, 09:55:33–48 |
| 18 | TCP 7680, WKS-002 → WKS-001 | `Test-NetConnection 10.20.10.100 -Port 7680` | Blocked | Not proof — `False`, but nothing listens on 7680 since D-067, so the test cannot tell the rule from a closed port (LL-040). The rule is proven by its policy state (check 14) |
| 19 | Positive controls | 445 to FS01, 389 to DC01 from WKS-002 | Open | PASS |
| 20 | WinRM from WKS-002 | 5985 to FS01 and DC01 | Blocked — WKS-002 is not `H_WKS001` (D-051) | PASS |

**Note on checks 17–20:** the outputs were recorded in the build session but not saved as files; the results above are as reported. A first ping from WKS-002 to the servers returned one `PingSucceeded False`; a re-test gave 4 of 4 replies. It was not reproduced and is not treated as a finding.

### OWNER RIGHTS on the computer OUs (D-070)

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 21 | Risk before the change | As `adm-ewan.campbell`, owner of WKS-002: `dsacls <WKS-002> /G …:RPWP;msDS-AllowedToActOnBehalfOfOtherIdentity` | — | Granted — the owner could give himself a right that is not delegated; removed straight away, 0 explicit entries left |
| 22 | After the change | The same `dsacls` on WKS-002 and on a new `TEST-HD03` created by the help desk — [screenshot](screenshots/phase15_owner_rights_after.png) | Refused on both; owner unchanged | PASS — *The command failed to complete successfully*; with `2>&1`: *Access is denied.* (LL-086) |
| 23 | Delegation still works | `New-ADComputer TEST-HD03`, `Remove-ADComputer` as help desk | Create and delete succeed | PASS — `TEST-HD03` count 0 afterwards |

### Two department groups (D-047 update) and incidents

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 24 | User in `GG_SALES` and `GG_FINANCE` | `whoami /groups`, `net use`, `dir \\FS01\Departments` as `liam.murray` — [screenshot](screenshots/phase15_d047_two_groups.png), [mappings](../../incidents/screenshots/INC007_fix_e2.png) | Find out which `T:` is mapped | One `T:`, to **Sales**; Finance reachable by UNC path |
| 25 | INC007 — wrong group membership | Before → symptom → investigation → fix → after | See the incident | PASS — [INC007](../../incidents/INC007-wrong-group-membership.md) |
| 26 | INC005 — share permission Read | Before → symptom → investigation → fix → after | See the incident | PASS — [INC005](../../incidents/INC005-share-permission-read-only.md) |
| 27 | End state | `GG_FINANCE` members; share access on `Departments` | 4 members; Authenticated Users Change | PASS — [screenshot](../../incidents/screenshots/INC007_fix_e1.png) |

## Evidence not captured

- The join itself (checks 11–12), the WKS-002 logon type, the port tests (checks 17–20) and the INC005 investigation were recorded in the build session; the provided part of the 2026-12-04 transcript ends before the join.
- `INC007_investigation_4728.png` was not provided; the 4728 event is quoted in INC007 from the build notes.
- The `.vmx` MAC listing of all VMs was pasted in the build chat only.
- The WKS-001 RSoP report (`phase15_rsop_wks001.xml`) stays in `evidence-raw/`: the repository ignores `*.xml` so that no firewall configuration export can be committed by mistake.

## Output

Share script, 2026-12-03 (WKS-001, prompts shortened):

```text
PS> Invoke-Command -ComputerName FS01 -FilePath C:\Scripts\12-New-FileShares.ps1    # old copy, by mistake
=== Folders ===
[=] DIR  D:\Shares
…
=== NTFS ===
[+] ACL  D:\Shares
…
PS> Invoke-Command -ComputerName FS01 { foreach ($p in 'D:\Shares\Company', 'D:\Shares\Departments\Finance') { icacls $p } }
D:\Shares\Company PAKNAOO\DL_FS_Company_RW:(RX,WD,AD)
                  PAKNAOO\DL_FS_Company_RW:(OI)(CI)(IO)(M)
                  NT AUTHORITY\SYSTEM:(I)(OI)(CI)(F)
                  BUILTIN\Administrators:(I)(OI)(CI)(F)

PS> Select-String -Path C:\Scripts\12-New-FileShares.ps1 -Pattern 'Remove-OwnerEntry|=== Root ===' | Select-Object LineNumber, Line
       100 function Remove-OwnerEntry {
       145 Write-Host "`n=== Root ==="
       167 foreach ($p in $subfolders) { Remove-OwnerEntry $p }
PS> Invoke-Command -ComputerName FS01 -FilePath C:\Scripts\12-New-FileShares.ps1    # new version
=== Root ===
[=] DIR  D:\Shares
[+] ACL  D:\Shares
=== Folders ===
[=] DIR  D:\Shares\Company
…
=== NTFS ===
[=] ACE  D:\Shares\Company  no explicit owner entry
…  (eight folders)
[+] ACL  D:\Shares\Company
…
=== SMB shares ===
[=] SHR  \\FS01\Company
[=] SHR  \\FS01\Departments
Done.
```

DHCP and reservation, 2026-12-04:

```text
TimeCreated    : 04/12/2026 08:51:30
Id             : 1044

IPAddress      : 10.20.10.101
ClientId       : 00-0c-29-da-eb-31
HostName       : DESKTOP-5QR5BV6.ad.paknaoo.test
AddressState   : Active
…  (reservation created from the lease, then re-created after the MAC change)
IPAddress 10.20.10.100  ClientId 00-50-56-3a-15-9c  Name WKS-001.ad.paknaoo.test
IPAddress 10.20.10.101  ClientId 00-50-56-3a-16-02  Name WKS-002.ad.paknaoo.test
```

After the failed join attempt:

```text
PS> Get-ADComputer -Filter "Name -eq 'WKS-002'" | Select-Object DistinguishedName
PS> Invoke-Command -ComputerName DC01 { Get-WinEvent -FilterHashtable @{LogName='Security'; Id=4741,4742,4743,4724,4625,4771; StartTime=[datetime]'2026-12-04 09:19:00'} … }
No events were found that match the specified selection criteria.
PS> Get-ADUser adm-ewan.campbell -Properties badPwdCount, LockedOut | Select-Object SamAccountName, badPwdCount, LockedOut
adm-ewan.campbell           0     False
```

OWNER RIGHTS test (`adm-ewan.campbell`, from its transcript and screenshot):

```text
PS> (Get-Acl "AD:$dn").Owner
PAKNAOO\adm-ewan.campbell
PS> dsacls $dn /G 'PAKNAOO\adm-ewan.campbell:RPWP;msDS-AllowedToActOnBehalfOfOtherIdentity' | Select-Object -Last 1
The command completed successfully
PS> dsacls $dn /R 'PAKNAOO\adm-ewan.campbell' | Select-Object -Last 1
The command completed successfully
PS> (Get-Acl "AD:$dn").Access | Where-Object { -not $_.IsInherited -and $_.IdentityReference -like '*adm-ewan*' } | Measure-Object
    0
#   OWNER RIGHTS: ReadControl added to OU=Workstations and OU=Servers by the administrator:
#   dsacls <OU> /I:S /G "OWNER RIGHTS:RC;;computer"
PS> dsacls $dn /G 'PAKNAOO\adm-ewan.campbell:RPWP;msDS-AllowedToActOnBehalfOfOtherIdentity' | Select-Object -Last 1
The command failed to complete successfully.
PS> New-ADComputer -Name TEST-HD03 -Path $ouWks
PS> (Get-Acl "AD:$t").Owner
PAKNAOO\adm-ewan.campbell
PS> dsacls $t /G 'PAKNAOO\adm-ewan.campbell:RPWP;msDS-AllowedToActOnBehalfOfOtherIdentity' | Select-Object -Last 3
The command failed to complete successfully.
PS> Remove-ADComputer TEST-HD03 -Confirm:$false
PS> dsacls $dn /G '…' 2>&1 | Select-Object -Last 4
Access is denied.
The command failed to complete successfully.
```

WKS-002 after the join (local administrator session):

```text
PS> whoami; hostname
paknaoo\administrator
WKS-002
PS> Test-ComputerSecureChannel
True
PS> gpupdate /target:computer /force
Computer Policy update has completed successfully.
PS> $x.Rsop.ComputerResults.GPO | Where-Object { … Enabled, FilterAllowed, not AccessDenied } | Select-Object -ExpandProperty Name | Sort-Object
Default Domain Policy
GPO-Audit-Policy
GPO-CMP-Inactivity-Lock
GPO-WKS-Firewall
GPO-WKS-LAPS
GPO-WKS-Security-Baseline
Local Group Policy
PS> (Get-ItemProperty HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\System).InactivityTimeoutSecs
900
PS> (Get-ExecutionPolicy -List | Where-Object Scope -eq 'MachinePolicy').ExecutionPolicy
RemoteSigned
PS> Get-NetFirewallRule -PolicyStore ActiveStore -Name 'WKS-Block-*' | Select-Object Name, Action, PolicyStoreSourceType
WKS-Block-RPC-EPM-In  Block  GroupPolicy
WKS-Block-DO-TCP-In   Block  GroupPolicy
WKS-Block-DO-UDP-In   Block  GroupPolicy
04/12/2026 09:40:04 10015 The managed account password needs to be updated due to one or more reasons (0x7A06):
04/12/2026 09:40:04 10018 LAPS successfully updated Active Directory with the new password.
04/12/2026 09:40:04 10020 LAPS successfully updated the local admin account with the new password.
04/12/2026 09:40:04 10004 LAPS policy processing succeeded.
04/12/2026 09:47:00 10016 The managed account password does not need to be updated at this time.
```
