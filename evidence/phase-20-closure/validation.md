# Phase 20 — Closure: validation

**Date:** 2026-12-18 · **Scope:** close the repository as a finished, self-contained project: remove forward-looking references, audit everything for sanitisation before the repository is public, delete the last VMware snapshot, write the final README · **Checked from:** the repository at commit `e60ceb2` (247 files, including 193 screenshots and three HTML reports); the FW01 Snapshot Manager on the host · **Lesson:** LL-118

## Checks

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | Old VMware snapshot of FW01 | Snapshot Manager of FW01 on the host — [screenshot](screenshots/phase20_fw01_snapshot_manager_after.png) | No snapshot | PASS — only *You Are Here*; *Snapshot 1* from after installation deleted (Phase 17 notes) |
| 2 | Forward-looking references | `git grep` for references to planned follow-up work, monitoring and security tools, in every Markdown and script file | None outside the rewritten README | Before: 19 lines in five files (README, `docs/decisions.md`, `docs/architecture.md`, INC007, INC011). After: none. Design rationale that depended on them is kept in neutral terms (D-001, D-012, D-077, D-091 and others); results, dates and evidence unchanged |
| 3 | Host data in text | `git grep` for the host name, the host account and user path, in every text file including the HTML reports | None | PASS — none |
| 4 | Secrets in text | `git grep` for private keys, `keySafe` values, passwords in commands or output, `-AsPlainText` use | None | PASS — `-AsPlainText` appears only in sentences stating it was not used; scripts take passwords only as `SecureString` or through `Read-Host -AsSecureString` |
| 5 | Files that must never be committed | `git ls-files` for `*.txt`, `*.xml`, `*.vmx`, `*.log`, `*.csv`, `evidence-raw/`, `gpo-backup`, SSH keys; `.gitignore` | None | PASS — none tracked; `.gitignore` blocks `evidence-raw/`, `*.xml`, VMware artefacts and `evidence/**/*.txt` |
| 6 | Host data and secrets on screenshots | OCR (`tesseract`) of all 193 screenshots, searched for the host name, host user paths, keys, tokens, DSRM and LAPS values; host-side screenshots (VM settings, `.vmx` excerpts, Snapshot Manager, Virtual Network Editor) also checked visually | None | **One finding, fixed:** `evidence/phase-10-gpo/screenshots/phase10_host_winrm_after.png` showed the host prompt `PS C:\Users\<host account>\repos\…>` and the transcript path. Masked: prompts shortened to `PS>`, the path shown as `<repo>\evidence-raw\…` (LL-118). The other host-side screenshots show only `D:\` VM paths. LAPS screenshots show metadata and decryption status only |
| 7 | Domain SIDs | `git grep` for the domain SID | — | Present in the Phase 14 validation (2 lines) and in the raw drive-mapping GPO report of Phase 12 (6 lines). Kept: they identify objects in an isolated test domain and are not secrets; a note is in the README. Later validation pages shorten them to `S-1-5-21-…` |

**Notes**

- **History:** the unmasked version of the Phase 10 screenshot remains in the repository's commit history from Phase 10 to Phase 19; only the current version is masked. It shows the host account's user path, not the host name, a password or a key. Rewriting the history would change every commit hash recorded in the build log from Phase 10 on.
- **Open items at closure** stay documented as known limitations, not pursued further: LL-110 (WKS-001 still decrypts BK01's LAPS password without the group membership), creator entries on a computer created by a delegated role (D-070 update), a retry of the copy to BK01 in `Start-DC01Backup.ps1` (D-084 update).
- **README:** rewritten from a placeholder into the final project page: purpose, skills shown, environment with a diagram, featured case studies, all incidents, security design, known limitations, how to read the repository, evidence handling.

## Evidence not captured

- The deletion of the snapshot itself is not recorded; the screenshot shows the result.
- The repository was made public by the owner on 2026-12-18 (as reported).
