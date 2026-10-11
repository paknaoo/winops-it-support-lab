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

**Date:** 2026-10-11 · **Commit:** _to be added_ · **Evidence:** [phase-01-vmware-networks/validation.md](../evidence/phase-01-vmware-networks/validation.md)

- Created four host-only VMnets in Virtual Network Editor (VMware Workstation Pro 25H2), renamed with a `winops-` prefix: VMnet12 `winops-users`, VMnet13 `winops-servers`, VMnet14 `winops-backup`, VMnet15 `winops-mgmt`.
- Disabled VMware DHCP on all four; addressing will come from OPNsense and DC01.
- Connected a host virtual adapter to `winops-mgmt` only (10.20.40.1/24), in line with D-001.
- Left VMnet8 (NAT, 192.168.126.0/24, gateway 192.168.126.2) unchanged as the WAN for FW01.
- Confirmed that no existing network on the host overlaps 10.20.0.0/16.
- Updated **D-001** (MGMT is VMnet15, not VMnet40) and recorded **D-002**: named host-only VMnets for all lab segments — see [decisions.md](decisions.md).
