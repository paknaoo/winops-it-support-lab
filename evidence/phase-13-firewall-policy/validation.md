# Phase 13 — Restrictive firewall policy on FW01: validation

**Date:** 2026-10-31 · **Host:** FW01 — OPNsense 26.7.7 · **Validated from:** WKS-001 (functional and negative tests, as `PAKNAOO\Administrator`), the host on MGMT (SSH, web GUI, MGMT negative test) and the FW01 Live View

## Checks

### Build and cutover

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | Traffic inventory under TEMP-BUILD | Logging on the TEMP-BUILD rules, Live View filtered on the label — [1](screenshots/phase13_inventory_1.png), [2](screenshots/phase13_inventory_2.png), [3](screenshots/phase13_inventory_adws_9389.png) | Real flows between segments and to the internet | PASS — included TCP 9389 (ADWS) from WKS-001 to DC01, missing from the planned list (LL-056) |
| 2 | Aliases | Firewall → Aliases — [screenshot](screenshots/phase13_aliases.png) | 3 hosts, 1 network, 5 port groups as D-049 | PASS |
| 3 | Rules built above TEMP-BUILD | Rules per interface before the cutover — [USERS](screenshots/phase13_rules_users_build.png), [SERVERS](screenshots/phase13_rules_servers_build.png), [MGMT](screenshots/phase13_rules_mgmt_build.png) | New pass rules and the logged block rule in place, TEMP-BUILD still enabled | PASS |
| 4 | Cutover | TEMP-BUILD rules disabled, not deleted; *Default allow LAN* rules on MGMT disabled — [screenshot](screenshots/phase13_cutover_temp_build_disabled.png) | Web GUI and SSH still reachable from the host | PASS — new SSH session after the change |
| 5 | Clean-up | TEMP-BUILD and *Default allow LAN* rules deleted after the tests | Only the final rules remain | PASS — final rules in checks 30–32 |

### Administrative access to FW01

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 6 | GUI and SSH settings | System → Settings → Administration — [screenshot](screenshots/phase13_admin_settings_gui_ssh.png) | Web GUI and SSH listen on MGMT only; SSH password login off | PASS |
| 7 | Listening sockets | `sockstat -4l` on FW01 — [screenshot](screenshots/phase13_ssh_tests.png) | `lighttpd` and `sshd` only on 10.20.40.254 and 127.0.0.1 | PASS |
| 8 | SSH with the key | `ssh -i …\fw01_ed25519 root@10.20.40.254` from the host — [screenshot](screenshots/phase13_ssh_tests.png) | Logged in after the key passphrase | PASS |
| 9 | Host key on first connection | ED25519 fingerprint shown by the client | `SHA256:A1KpO4p7vwi4uVmATWm3vxsut2QMcQa7E2iWi6su/ok`, as listed by FW01 | PASS — see note |
| 10 | SSH without a key | `ssh -o PubkeyAuthentication=no root@10.20.40.254` — [screenshot](screenshots/phase13_ssh_tests.png) | `Permission denied (publickey)` | PASS |
| 11 | GUI and SSH from USERS | WKS-001 → `10.20.10.254:443` and `:22` — [terminal](screenshots/phase13_neg_tests_wks001.png), [Live View](screenshots/phase13_neg_tests_livelog.png) | Refused, blocked and logged | PASS — `BLOCK: USERS default deny` |

### Functional tests after the cutover

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 12 | Group Policy | `gpupdate /force` on WKS-001 | Computer and user policy complete | PASS |
| 13 | Secure channel | `Test-ComputerSecureChannel`, `nltest /sc_verify:ad.paknaoo.test` | True, `NERR_Success`, Kerberos | PASS |
| 14 | DNS | `Resolve-DnsName fs01.ad.paknaoo.test`, `Resolve-DnsName www.microsoft.com` | Internal and external names resolve through DC01 | PASS |
| 15 | Time | `w32tm /resync`, `w32tm /query /source` | Source `DC01.ad.paknaoo.test` | PASS |
| 16 | AD, DHCP and GPO tools (RSAT) | `Get-ADUser`, `Get-DhcpServerv4Scope -ComputerName dc01`, `Get-GPO` | Results returned (needs ADWS 9389 and RPC) | PASS |
| 17 | SMB to FS01 | `Get-ChildItem \\fs01\Company` | File listed | PASS |
| 18 | WinRM to the servers | `Invoke-Command -ComputerName dc01, fs01 { hostname }` | DC01, FS01 | PASS |
| 19 | Web from USERS | `Invoke-WebRequest https://www.microsoft.com` | 200 | PASS |
| 20 | ICMP inside the lab | `Test-Connection dc01` | Replies | PASS |
| 21 | DHCP renewal | `ipconfig /release; ipconfig /renew` — [screenshot](screenshots/phase13_wks001_functional.png) | 10.20.10.100 from DHCP (reservation) | PASS |
| 22 | DC01 outbound | `Invoke-Command dc01 { w32tm /resync; Resolve-DnsName …; Invoke-WebRequest …; dcdiag /q }` — [screenshot](screenshots/phase13_servers_functional.png) | Resync from the internet NTP peers, external DNS, HTTPS 200, no `dcdiag` errors | PASS — see note |
| 23 | FS01 | `Invoke-Command fs01 { Test-ComputerSecureChannel; w32tm /query /source; Invoke-WebRequest … }` | True, DC01, 200 | PASS |

### Negative tests

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 24 | DNS bypassing DC01 | WKS-001: `Resolve-DnsName … -Server 8.8.8.8` — [Live View](screenshots/phase13_neg_dns_quic_livelog.png) | No answer; UDP 53 to 8.8.8.8 blocked and logged | PASS |
| 25 | Port outside the policy | WKS-001 → FS01:3389 — [terminal](screenshots/phase13_neg_tests_wks001.png), [Live View](screenshots/phase13_neg_tests_livelog.png) | `TcpTestSucceeded : False`, blocked and logged | PASS |
| 26 | NTP bypassing DC01 | `w32tm /stripchart /computer:time.windows.com` — same screenshots | Error `0x800705B4` (timeout); UDP 123 blocked and logged | PASS |
| 27 | ICMP to the internet | `Test-Connection 1.1.1.1` — same screenshots | No reply; ICMP blocked and logged | PASS |
| 28 | MGMT to the lab segments | Host with a temporary route through MGMT (as administrator) → DC01:5985 and ICMP — [terminal](screenshots/phase13_neg_mgmt_route_test.png), [Live View](screenshots/phase13_neg_mgmt_livelog.png) | Path through VMnet15 from 10.20.40.1; blocked by `BLOCK: MGMT default deny` | PASS — route removed afterwards (D-038) |
| 29 | QUIC | Live View on 10.20.10.100 after the WKS-001 restart — [screenshot](screenshots/phase13_livelog_quic_udp443.png) | UDP 443 blocked; HTTPS over TCP works (check 19) | PASS — expected noise (D-052) |

### Final state

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 30 | USERS rules | [screenshot](screenshots/phase13_final_rules_users.png) | 8 pass rules and the logged block rule, no TEMP-BUILD | PASS |
| 31 | SERVERS rules | [screenshot](screenshots/phase13_final_rules_servers.png) | 5 pass rules and the logged block rule, no TEMP-BUILD | PASS |
| 32 | MGMT rules | [screenshot](screenshots/phase13_final_rules_mgmt.png) | Automatic anti-lockout rules and `BLOCK: MGMT default deny` only | PASS |
| 33 | After the clean-up | `Invoke-Command dc01, fs01 { hostname }`; `Invoke-WebRequest` | DC01, FS01; 200 | PASS |
| 34 | Group Policy after the clean-up | `gpupdate /force` | Computer and user policy complete | FAIL, then PASS after a restart of WKS-001 — [INC008](../../incidents/INC008-gpupdate-computer-policy-hang.md) |
| 35 | Group Policy after the restart | Group Policy Operational log | Boot policy 4000 → 8000, manual computer 4004 → 8004, user 4005 → 8005 | PASS — boot processing in 3 seconds |

**Note on check 4:** existing connections survived the change, because pf keeps the state of connections opened under TEMP-BUILD. The test after the cutover had to open new connections (LL-059).

**Note on check 9:** the client showed the ED25519 fingerprint at the first connection, and it matches the one FW01 lists in its banner. The builder compared it with the FW01 console. The screenshot shows the banner received through the same SSH session; the out-of-band comparison is the VMware console, which is what makes the check meaningful.

**Note on check 22:** `w32tm /query /status | Select-String …` inside `Invoke-Command` printed only blank lines (the same display problem as LL-055), so the status lines are not in the evidence. The successful `w32tm /resync` on DC01 — the PDC, which syncs from `pool.ntp.org` — is the evidence that NTP to the internet works. `dcdiag /q` prints only errors and printed nothing.

**Note on checks 24–28:** the `Resolve-DnsName` and `Test-Connection` commands ran with `-ErrorAction SilentlyContinue` and printed nothing; the proof is the Live View entries at the same time (10:12). Port 443 and 22 on 10.20.10.254 are refused twice over: the USERS block rule drops the packets, and the services listen only on MGMT (check 7).

**Note on check 28:** the first attempt from the host ran without administrator rights. `New-NetRoute` failed with *Access is denied*, the test went out through the host's Wi-Fi and its result meant nothing — the trap of LL-034 again (LL-058). The repeated test shows `InterfaceAlias` VMnet15 and `SourceAddress` 10.20.40.1.

**Note on check 34:** the network path was excluded as the cause: in the same `gpupdate` run, user policy reached DC01 over LDAP and SYSVOL in under a second, and the Live View filtered on `10.20.20` showed no blocks from USERS. The Live View screenshot (`phase13_livelog_search_10.20.20.png`) is recorded in the build notes but was not provided.

## Observed traffic that needs no rule

| Traffic | Where | Seen as | Assessment |
|---|---|---|---|
| NetBIOS UDP 137/138 broadcasts from WKS-001 and DC01 to `.255` — [screenshot](screenshots/phase13_livelog_netbios_noise.png) | USERS, SERVERS | `BLOCK: <IF> default deny` | Broadcasts that FW01 also receives on the segment; blocking them affects nothing else. NetBIOS over TCP/IP is to be disabled through DHCP in Phase 14 |
| UDP 137 from 169.254.247.104 to 169.254.255.255 at 07:16 | USERS | `Default deny / state violation rule` (built-in) | Before the explicit rules existed; the TEMP-BUILD rule only matched USERS net sources (D-007). The address is the one WKS-001 self-assigned in INC002, so it is most likely WKS-001 during start-up; not investigated |
| QUIC, UDP 443 to the internet | USERS | `BLOCK: USERS default deny` | Deliberate (D-052); clients fall back to TCP 443 |
| Single TCP packets with flags `RA` to port 443 — [screenshot](screenshots/phase13_block_details_tcpflags.png) | USERS | `BLOCK: USERS default deny` | Not new connections (no `S` flag): late resets after the state was closed. HTTPS works (check 19). The idea that deleting the rules cleared the states is not confirmed (LL-060) |

## Evidence not captured

- `phase13_livelog_search_10.20.20.png` (check 34) and `phase13_gpupdate_after_reboot.png` (check 35) were not provided. Check 35 is backed by the transcript output below.
- The host's PowerShell transcript is not published. The host screenshots have the user profile path masked; prompts are shortened to `PS>` below.

## Output

From WKS-001 after the cutover (prompts shortened):

```text
PS> whoami; hostname
paknaoo\administrator
WKS-001
PS> gpupdate /force
Computer Policy update has completed successfully.
User Policy update has completed successfully.
PS> Test-ComputerSecureChannel
True
PS> nltest /sc_verify:ad.paknaoo.test
Flags: 800000b0 HAS_IP  HAS_TIMESERV  Authentication Service: Kerberos
Trusted DC Name \\DC01.ad.paknaoo.test
Trusted DC Connection Status Status = 0 0x0 NERR_Success
Trust Verification Status = 0 0x0 NERR_Success
PS> Resolve-DnsName fs01.ad.paknaoo.test | Select-Object Name, IPAddress
fs01.ad.paknaoo.test 10.20.20.20
PS> Resolve-DnsName www.microsoft.com | Select-Object -First 1 Name
www.microsoft.com
PS> w32tm /resync; w32tm /query /source
The command completed successfully.
DC01.ad.paknaoo.test
PS> Get-ADUser fiona.grant | Select-Object SamAccountName
fiona.grant
PS> Get-DhcpServerv4Scope -ComputerName dc01 | Select-Object ScopeId, State
10.20.10.0 Active
PS> Get-GPO -Name GPO-Audit-Policy | Select-Object DisplayName
GPO-Audit-Policy
PS> Get-ChildItem \\fs01\Company | Select-Object -First 1 Name
fiona_company_test.txt
PS> Invoke-Command -ComputerName dc01, fs01 -ScriptBlock { hostname }
DC01
FS01
PS> (Invoke-WebRequest https://www.microsoft.com -UseBasicParsing).StatusCode
200
PS> Test-Connection dc01 -Count 2 | Select-Object Address, StatusCode
dc01             0
dc01             0
PS> ipconfig /release; ipconfig /renew
PS> Get-NetIPAddress -InterfaceAlias Ethernet0 -AddressFamily IPv4 | Select-Object IPAddress, PrefixOrigin
10.20.10.100         Dhcp

PS> Invoke-Command -ComputerName dc01 -ScriptBlock {
    w32tm /resync
    w32tm /query /status | Select-String 'Source|Last Successful'
    Resolve-DnsName www.microsoft.com | Select-Object -First 1 Name
    (Invoke-WebRequest https://www.microsoft.com -UseBasicParsing).StatusCode
    dcdiag /q
}
Sending resync command to local computer
The command completed successfully.
Name           : www.microsoft.com
200

PS> Invoke-Command -ComputerName fs01 -ScriptBlock {
    Test-ComputerSecureChannel; w32tm /query /source
    (Invoke-WebRequest https://www.microsoft.com -UseBasicParsing).StatusCode
}
True
DC01.ad.paknaoo.test
200
```

Negative tests from WKS-001:

```text
PS> Resolve-DnsName www.microsoft.com -Server 8.8.8.8 -DnsOnly -QuickTimeout -ErrorAction SilentlyContinue
PS> Test-NetConnection fs01 -Port 3389 -WarningAction SilentlyContinue | Select-Object RemoteAddress, RemotePort, TcpTestSucceeded
10.20.20.20         3389            False
PS> w32tm /stripchart /computer:time.windows.com /samples:1 /dataonly
Tracking time.windows.com [51.145.123.29:123].
10:12:39, error: 0x800705B4
PS> Test-Connection 1.1.1.1 -Count 2 -ErrorAction SilentlyContinue | Select-Object Address, StatusCode
PS> Test-NetConnection 10.20.10.254 -Port 443 -WarningAction SilentlyContinue | Select-Object RemoteAddress, RemotePort, TcpTestSucceeded
10.20.10.254         443            False
PS> Test-NetConnection 10.20.10.254 -Port 22 -WarningAction SilentlyContinue | Select-Object RemoteAddress, RemotePort, TcpTestSucceeded
10.20.10.254          22            False
```

FW01 Live View for the same tests (from the screenshots):

```text
USERS  In  10:12:05–08  UDP   10.20.10.100 -> 8.8.8.8:53          block  BLOCK: USERS default deny
USERS  In  10:12:13–28  TCP   10.20.10.100 -> 10.20.20.20:3389    block  BLOCK: USERS default deny
USERS  In  10:12:40     UDP   10.20.10.100 -> 51.145.123.29:123   block  BLOCK: USERS default deny
USERS  In  10:12:41–46  ICMP  10.20.10.100 -> 1.1.1.1             block  BLOCK: USERS default deny
USERS  In  10:12:50–13:05 TCP 10.20.10.100 -> 10.20.10.254:443    block  BLOCK: USERS default deny
USERS  In  10:13:17–32  TCP   10.20.10.100 -> 10.20.10.254:22     block  BLOCK: USERS default deny
MGMT   In  10:23:08–23  TCP   10.20.40.1 -> 10.20.20.10:5985      block  BLOCK: MGMT default deny
MGMT   In  10:23:29     ICMP  10.20.40.1 -> 10.20.20.10           block  BLOCK: MGMT default deny
```

From the host, MGMT test (run as administrator, prompts shortened):

```text
PS> New-NetRoute -DestinationPrefix 10.20.20.0/24 -InterfaceAlias "VMware Network Adapter VMnet15" -NextHop 10.20.40.254 -PolicyStore ActiveStore | Out-Null
PS> Find-NetRoute -RemoteIPAddress 10.20.20.10 | Select-Object InterfaceAlias, NextHop -Last 1
VMware Network Adapter VMnet15 10.20.40.254
PS> Test-NetConnection 10.20.20.10 -Port 5985 -WarningAction SilentlyContinue | Select-Object InterfaceAlias, SourceAddress, PingSucceeded, TcpTestSucceeded
InterfaceAlias                 SourceAddress PingSucceeded TcpTestSucceeded
VMware Network Adapter VMnet15 10.20.40.1            False            False
PS> Remove-NetRoute -DestinationPrefix 10.20.20.0/24 -NextHop 10.20.40.254 -Confirm:$false
```

From the host, SSH (prompts shortened):

```text
PS> ssh -i "$HOME\.ssh\fw01_ed25519" root@10.20.40.254
ED25519 key fingerprint is SHA256:A1KpO4p7vwi4uVmATWm3vxsut2QMcQa7E2iWi6su/ok.
root@FW01:~ # sockstat -4l | grep -E ':22 |:443 '
root     lighttpd   23918  7 tcp4   127.0.0.1:443         *:*
root     lighttpd   23918 10 tcp4   10.20.40.254:443      *:*
root     sshd       41198  6 tcp4   10.20.40.254:22       *:*
root     sshd       41198  9 tcp4   127.0.0.1:22          *:*
PS> ssh -o PubkeyAuthentication=no root@10.20.40.254
root@10.20.40.254: Permission denied (publickey).
```

From WKS-001 after the restart (check 35):

```text
PS> gpupdate /force
Computer Policy update has completed successfully.
User Policy update has completed successfully.
PS> Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-GroupPolicy/Operational'; StartTime=(Get-Date).AddMinutes(-10)} | …
31/10/2026 10:54:00 4000 Starting computer boot policy processing for PAKNAOO\WKS-001$.
31/10/2026 10:54:04 8000 Completed computer boot policy processing for PAKNAOO\WKS-001$ in 3 seconds.
31/10/2026 10:57:36 4004 Starting manual processing of policy for computer PAKNAOO\WKS-001$.
31/10/2026 10:57:37 8004 Completed manual processing of policy for computer PAKNAOO\WKS-001$ in 0 seconds.
31/10/2026 10:57:37 4005 Starting manual processing of policy for user PAKNAOO\Administrator.
31/10/2026 10:57:37 8005 Completed manual processing of policy for user PAKNAOO\Administrator in 0 seconds.
```
