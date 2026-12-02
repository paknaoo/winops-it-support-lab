# INC012 — DHCP server not authorised after DC01 starts

| | |
|---|---|
| **Dates** | 2026-11-25 (first occurrence), 2026-12-01 (recurrence and fix), 2026-12-02 (confirmation) |
| **Type** | Real fault during the build, not a simulation |
| **Affected** | WKS-001; any DHCP client in USERS |
| **Impact** | No lease for about an hour after a lab start: APIPA address, no Kerberos, no access to the domain |
| **OSI layer** | Layer 7 — authorisation of the DHCP Server service in AD; the network path was proven to work |
| **Related** | [INC002](INC002-apipa-dhcp-relay.md) (same symptom, different cause), [D-058](../docs/decisions.md), [Phase 14 validation](../evidence/phase-14-delegation-laps/validation.md), LL-064 – LL-069 |

## Issue

After a lab start on 2026-11-25, following a long shutdown, WKS-001 had no IP address from DHCP and could not reach the domain.

## Symptoms

```text
PS> Invoke-Command -ComputerName DC01 { … }
[DC01] Connecting to remote server DC01 failed … errorcode 0x80090311 occurred while using Kerberos authentication:
We can't sign you in with this credential because your domain isn't available.
PS> klist
Cached Tickets: (0)
PS> ipconfig /all | Select-String 'IPv4|Default Gateway|DNS Servers'
   Autoconfiguration IPv4 Address. . : 169.254.247.104(Preferred)
   Default Gateway . . . . . . . . . :
   DNS Servers . . . . . . . . . . . : fec0:0:0:ffff::1%1
PS> nltest /dsgetdc:ad.paknaoo.test
Getting DC name failed: Status = 1355 0x54b ERROR_NO_SUCH_DOMAIN
```

The DHCP client log on WKS-001 had event 1001 at 09:57:40: *Your computer was not assigned an address from the network (by the DHCP Server) … error 0x79*. The administrator was signed in with cached credentials.

## Investigation

The symptom is the same as [INC002](INC002-apipa-dhcp-relay.md), where the firewall blocked DHCP. This time the path was checked layer by layer before any cause was assumed.

1. **Virtual hardware.** The WKS-001 adapter was connected and on `winops-users` ([screenshot](screenshots/INC012_wks001_adapter.png)); Windows showed `Ethernet0` up at 1 Gbps with MAC `00-50-56-3A-15-9C`.
2. **FW01.** All interfaces were up with their addresses ([screenshot](screenshots/INC012_fw01_interfaces.png)), and the relay was enabled on USERS towards DC01 ([screenshot](screenshots/INC012_fw01_dhcrelay.png)).
3. **Start order.** FW01's system log starts with `---<<BOOT>>---` at 09:45:46. DC01 started at 09:54:01 and WKS-001 at 09:55:23. FW01 and DC01 were both up before the client, so a start-order problem on the network side is ruled out.
4. **Did the requests leave USERS?** The FW01 filter log shows the client's broadcasts passed by USERS rule 1 (the DHCP rule of D-026), six times between 09:55 and 10:30:

   ```text
   2026-11-25T09:55:38 … vmx3,match,pass,in,4,…,udp,328,0.0.0.0,255.255.255.255,68,67
   2026-11-25T10:02:43 … vmx3,match,pass,in,4,…,udp,328,0.0.0.0,255.255.255.255,68,67
   …  (10:09:49, 10:16:22, 10:22:56, 10:29:29)
   ```

5. **Did the relay forward them?** The relay log shows 48 requests forwarded to DC01 in six rounds of eight, from 09:55:37 to 10:30:59, and no reply:

   ```text
   2026-11-25T09:55:37 dhcrelay … forwarded BOOTREQUEST for 00:50:56:3a:15:9c to 10.20.20.10
   …
   2026-11-25T10:30:59 dhcrelay … forwarded BOOTREQUEST for 00:50:56:3a:15:9c to 10.20.20.10
   ```

6. **What did DC01 do with them?** AD DS was running at 10:10 ([screenshot](screenshots/INC012_dc01_services_time.png)). The DHCP server's counters showed one Discover and one Offer since its start — those were the later manual renewal; the 48 relayed requests were not counted. The System log on DC01 gave the reason:

   ```text
   25/11/2026 09:54:38  7036 The DHCPServer service entered the running state.
   25/11/2026 09:54:48  1059 The DHCP service failed to see a directory server for authorization.
   25/11/2026 09:54:48  1046 The DHCP/BINL service on the local machine … has determined that it is not authorized to start.
                             It has stopped servicing clients.
   25/11/2026 10:54:48  1044 The DHCP/BINL service on the local machine … has determined that it is authorized to start.
                             It is servicing clients now.
   ```

   The DHCP audit log shows the same: `Unreachable Domain` and `Authorization failure, stopped servicing` at 09:54:48, `Authorized(servicing)` at 10:54:48, and nothing about the 48 requests in between — an unauthorised server does not log requests it ignores (LL-068).

7. **Why no lease after 10:54?** By then the client had stopped its retries: the last relayed round ended at 10:30:59, about 35 minutes after boot. A manual `ipconfig /renew` at 12:08:59 got the lease at once, and the relay log shows requests and replies from that point.

## Root cause

The DHCP Server service on DC01 started 37 seconds after boot and checked its authorisation in AD ten seconds later, before AD DS was ready to answer. The check failed (1059), so the server marked itself unauthorised (1046) and ignored all clients until its next check, one hour later (1044). A single domain controller that is also the DHCP server makes this a start-up race between two services on the same machine.

## Resolution

- **Immediate (2026-11-25):** `ipconfig /renew` on the client after 1044. The faster workaround, not needed that day, is `Restart-Service DHCPServer` on DC01 once AD DS is up.
- **Recurrence (2026-12-01):** a normal lab start reproduced the fault: DC01 booted at 09:52:44, the DHCP Server started at 09:53:20, and 1059/1046 followed at 09:53:30 ([screenshot](screenshots/INC012_dc01_events_recurrence.png)). WKS-001 was on APIPA again, although its lease from 25 November was valid until 3 December.
- **Permanent (D-058):** the DHCP Server service was set to start delayed, then DC01 was restarted:

  ```text
  PS> sc.exe qc DHCPServer | Select-String 'START_TYPE'
          START_TYPE         : 2   AUTO_START
  PS> sc.exe config DHCPServer start= delayed-auto
  [SC] ChangeServiceConfig SUCCESS
  PS> sc.exe qc DHCPServer | Select-String 'START_TYPE'
          START_TYPE         : 2   AUTO_START  (DELAYED)
  ```

  ([screenshot](screenshots/INC012_dc01_delayed_auto.png))

## Validation

| Check | Command / source | Expected | Result |
|---|---|---|---|
| Start type | `sc.exe qc DHCPServer` | `AUTO_START (DELAYED)` | PASS |
| Authorised at start, 2026-12-01 | DC01 System log ([screenshot](screenshots/INC012_dc01_events_after_fix.png)) | DHCP Server after AD DS; 1044, no 1046 | PASS — boot 10:10:25, DHCP Server 10:12:57, 1044 |
| Client recovers on its own, 2026-12-01 | `ipconfig /all` on WKS-001 ([screenshot](screenshots/INC012_wks001_lease_after_fix.png)) | Lease without manual action | PASS — APIPA at 10:15:17, lease 10:15:24 on the client's next retry |
| Normal lab start, 2026-12-02 | DC01 System log; WKS-001 boot time and lease | 1044 at start; lease at boot | PASS — DC01 boot 09:55:40, DHCP Server 09:58:10, 1044; WKS-001 boot 10:00:22, lease 10:00:30 |
| Domain access | `klist`, `gpupdate /force`, `gpresult` on WKS-001, 2026-12-01 | Tickets; policy applied from DC01 | PASS — 4 tickets; policy from `DC01.ad.paknaoo.test` at 10:19:37 |

```text
02/12/2026 09:55:50  7036 The Dhcp service entered the running state.
02/12/2026 09:58:10  7036 The DHCP Server service entered the running state.
02/12/2026 09:58:10  1044 The DHCP/BINL service on the local machine, belonging to the Windows Administrative domain
                          ad.paknaoo.test, has determined that it is authorized to start. It is servicing clients now.
PS> ipconfig /all | Select-String 'IPv4|Autoconfiguration|Lease'      # WKS-001, booted 10:00:22
   IPv4 Address. . . . . . . . . . . : 10.20.10.100(Preferred)
   Lease Obtained. . . . . . . . . . : 02 December 2026 10:00:30
```

## Observations, not causes

- **A valid lease did not keep the address.** On 2026-12-01 WKS-001 held a lease valid until 3 December, yet came up on APIPA. The expectation that an unexpired lease would carry the client over was wrong (LL-065); why the client dropped it was not investigated.
- **The client gives up.** On 2026-11-25 the retries stopped about 35 minutes after boot, before the server's hourly re-check. With the fix this no longer matters.
- **A false lead.** The first search of the FW01 filter log for port 67 also matched FW01's own DHCP client on the WAN interface (`vmx0`); the search had to be limited to `vmx3` (LL-067).

## Follow-up

- **D-058:** for about 2.5 minutes after DC01 starts, DHCP is not available. A client starting in that window gets APIPA briefly and recovers at its next retry, within minutes rather than an hour. The operational rule — start workstations only when DC01 is fully up — stays in [Lab operation](../docs/architecture.md#lab-operation).
- **Why it was quick to find:** the logged DHCP rule (D-026) and the relay log showed in minutes that the requests reached DC01, which moved the search from the network to the server.
- **Numbering:** the planned incident list (INC001–INC011) has no slot for this fault, so it takes the next free number.
