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

**Date:** 2026-10-15 · **Commit:** _to be added_ · **Evidence:** [phase-03-routing-rules/validation.md](../evidence/phase-03-routing-rules/validation.md)

- Verified the routing table: the four lab segments are directly connected and the default route points to the VMware NAT gateway on WAN.
- Added temporary logged pass rules on USERS and SERVERS, limited to each segment's own network and prefixed `TEMP-BUILD:` (**D-007**). BACKUP stays on default block until Phase 16; MGMT keeps the default LAN allow rule until Phase 13.
- Verified automatic Source NAT translates all lab networks to the WAN address.
- Checked that Unbound listens on all interfaces with no restrictive access lists, so DC01 can use it as its forwarder.
- Deferred end-to-end forwarding tests to Phases 04 and 09, when end hosts exist (**D-008**); open checks are tracked in the Phase 03 validation.
