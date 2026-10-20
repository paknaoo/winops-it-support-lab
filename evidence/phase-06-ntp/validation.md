# Phase 06 — NTP: validation

**Date:** 2026-10-20 · **Host:** DC01 — PDC emulator of `ad.paknaoo.test`

## Checks

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | VMware time synchronisation fully disabled | `DC01.vmx` — [screenshot](screenshots/phase06_dc01_vmx_timesync.png) | `tools.syncTime` and all seven `time.synchronize.*` entries set to `"FALSE"` | PASS |
| 2 | Baseline before the change | `w32tm /query /status` — [screenshot](screenshots/phase06_dc01_w32tm_before.png) | Record the starting state | Source `Local CMOS Clock`, ReferenceId `LOCL`, reported as stratum 1; client type `NT5DS` |
| 3 | Time source after the change | `w32tm /query /status` — [screenshot](screenshots/phase06_dc01_w32tm_after.png) | Source `x.pool.ntp.org`, stratum 2–4 | PASS — `2.pool.ntp.org` (129.250.35.250), stratum 3 |
| 4 | Configuration | `w32tm /query /configuration` | Type `NTP`, three `pool.ntp.org` peers | PASS |
| 5 | Peers | `w32tm /query /peers` | Three peers, state `Active` | PASS — strata 2, 3 and 2 |
| 6 | Clock offset | `w32tm /stripchart /computer:0.pool.ntp.org /samples:5 /dataonly` | Offset in milliseconds | PASS — −19.6 ms to −40.1 ms |
| 7 | NTP traffic leaves through FW01 to the pool | FW01 → Firewall → Log Files → Live View, filter 10.20.20.10 — [screenshot](screenshots/phase06_fw01_liveview_ntp_after.png) | UDP 123 from DC01 to the configured pool servers | PASS — see below |

Checks 3–6 are shown in one console [screenshot](screenshots/phase06_dc01_w32tm_after.png).

**Note on check 2:** stratum 1 is misleading here. With no time source configured, the PDC emulator of a new forest serves its own hardware clock and still announces itself as a primary reference. Members joining the domain would have accepted this time as authoritative (LL-017).

**Note on check 1:** the screenshot shows `nvme0:0.fileName = "DC01-000002.vmdk"`, which revealed that DC01 was running on a chain of snapshot delta disks (LL-018). The snapshots were consolidated afterwards; see the build log.

**Note on the time providers:** `VMICTimeProvider` (the Hyper-V integration time provider) is enabled by default on DC01. It receives no data on VMware and does not affect synchronisation, so it was left unchanged.

## Firewall log (check 7)

All entries: interface SERVERS, direction in, action pass, label `TEMP-BUILD: SERVERS outbound during build`.

| Protocol | Destination | Meaning |
|---|---|---|
| UDP | 129.250.35.250:123, 46.17.88.213:123, 103.146.103.230:123 | NTP to the three pool peers, repeated about every 64 seconds (poll interval 6) |
| UDP | 10.20.20.255:138 | NetBIOS Datagram Service broadcast — noted for Phase 13 together with UDP 137 from Phase 04 |

In Phase 04 DC01 sent NTP to 51.145.123.29, the Windows default time source ([Phase 04 Live View](../phase-04-dc01-build/screenshots/phase04_fw01_liveview_temp_build.png)). No traffic to that address appears in the captured window after the change. The two screenshots form the before-and-after evidence.

## Output

Before:

```text
PS> w32tm /query /status
Leap Indicator: 0(no warning)
Stratum: 1 (primary reference - syncd by radio clock)
Precision: -23 (119.209ns per tick)
Root Delay: 0.0000000s
Root Dispersion: 10.0000000s
ReferenceId: 0x4C4F434C (source name:  "LOCL")
Last Successful Sync Time: 20/10/2026 10:05:40
Source: Local CMOS Clock
Poll Interval: 6 (64s)

PS> w32tm /query /configuration
...
NtpClient (Local)
...
Type: NT5DS (Local)
```

Change and result:

```text
PS> w32tm /config /manualpeerlist:"0.pool.ntp.org,0x8 1.pool.ntp.org,0x8 2.pool.ntp.org,0x8" /syncfromflags:manual /reliable:yes /update
The command completed successfully.
PS> Restart-Service w32time
PS> w32tm /resync /rediscover
Sending resync command to local computer
The command completed successfully.

PS> w32tm /query /status
Leap Indicator: 0(no warning)
Stratum: 3 (secondary reference - syncd by (S)NTP)
Precision: -23 (119.209ns per tick)
Root Delay: 0.1594459s
Root Dispersion: 7.8347776s
ReferenceId: 0x81FA23FA (source IP:  129.250.35.250)
Last Successful Sync Time: 20/10/2026 10:23:20
Source: 2.pool.ntp.org,0x8
Poll Interval: 6 (64s)

PS> w32tm /query /peers
#Peers: 3

Peer: 1.pool.ntp.org,0x8
State: Active
Mode: 3 (Client)
Stratum: 2 (secondary reference - syncd by (S)NTP)

Peer: 0.pool.ntp.org,0x8
State: Active
Mode: 3 (Client)
Stratum: 3 (secondary reference - syncd by (S)NTP)

Peer: 2.pool.ntp.org,0x8
State: Active
Mode: 3 (Client)
Stratum: 2 (secondary reference - syncd by (S)NTP)

PS> w32tm /stripchart /computer:0.pool.ntp.org /samples:5 /dataonly
Tracking 0.pool.ntp.org [193.57.144.50:123].
Collecting 5 samples.
The current time is 20/10/2026 10:25:09.
10:25:09, -00.0251263s
10:25:11, -00.0232188s
10:25:13, -00.0216302s
10:25:15, -00.0195619s
10:25:17, -00.0400542s

PS> w32tm /query /configuration | Select-String -Pattern 'Type:','NtpServer:'
Type: NTP (Local)
NtpServer: 0.pool.ntp.org,0x8 1.pool.ntp.org,0x8 2.pool.ntp.org,0x8 (Local)
```
