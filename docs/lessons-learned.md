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
