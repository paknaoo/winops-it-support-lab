# INC007 — Wrong group membership exposes Finance data

| | |
|---|---|
| **Date** | 2026-12-04 (Phase 15) |
| **Type** | Simulated: a help desk mistake made on purpose, investigated with the lab's real tools |
| **Affected** | `liam.murray` (Sales) on WKS-002; the Finance department share |
| **Impact** | A Sales user could read Finance files |
| **OSI layer** | Layer 7 — authorisation by group membership |
| **Related** | [D-043](../docs/decisions.md), [D-072](../docs/decisions.md), [D-073](../docs/decisions.md), [Phase 15 validation](../evidence/phase-15-wks002/validation.md), LL-082, LL-083 |

## Issue

A Sales user can open the Finance department folder and read its files.

## Before

Liam on WKS-002 had only Sales groups in his token, `T:` mapped to Sales, and `\\FS01\Departments` showed only Sales ([screenshot](screenshots/INC007_before_liam_wks002.png)):

```text
PS> whoami /groups | Select-String 'GG_|DL_'
PAKNAOO\GG_SALES           Group  …
PAKNAOO\DL_FS_Sales_RW     Alias  … Local Group
PAKNAOO\DL_FS_Company_RW   Alias  … Local Group
PS> Get-ChildItem \\FS01\Departments | Select-Object Name
Sales
```

**The mistake:** at 10:35:48 the help desk added Liam to `GG_FINANCE` instead of a Sales group ([screenshot](screenshots/INC007_cause_helpdesk_add.png)).

## Symptoms

After his next logon, Liam saw and read Finance ([screenshot](screenshots/INC007_symptom_liam_wks002.png)):

```text
PS> Get-ChildItem \\FS01\Departments | Select-Object Name
Finance
Sales
PS> Get-ChildItem \\FS01\Departments\Finance | Select-Object -First 5 Name
fiona_test.txt
```

The local view did not match: `whoami /groups` still listed only the Sales groups, and `T:` still pointed to Sales.

## Investigation

1. **What does AD say?** `liam.murray` was a member of both `GG_SALES` and `GG_FINANCE`.
2. **Who changed it, and when?** The DC01 Security log had event 4728 (*a member was added to a security-enabled global group*) at 10:35:49: subject `adm-ewan.campbell`, group `GG_FINANCE`, member Liam. The delegation of D-060 made the change possible, and the audit of D-033 made it traceable to a named person.
3. **Why did the token on WKS-002 not show the new group?** The logon on WKS-002 at 10:38:21 was event 4624 with *Logon Type 11 (CachedInteractive)*: with fast logon optimisation (the Windows default; *Always wait for the network at computer startup and logon* is not set), Windows logged Liam on from cached credentials and built the local token from the groups cached at his previous logon. The Kerberos tickets fetched at 10:38:21 — the TGT and the service ticket for `cifs/FS01` — were new and carried `GG_FINANCE`, so FS01 granted access while the local token did not show it (LL-082).

## Root cause

A help desk account added the user to the wrong department group. In the lab the mistake was made deliberately to test the investigation and the fix.

## Resolution

1. **Remove the membership.** The help desk removed Liam from `GG_FINANCE` at 11:14:35 ([screenshot](screenshots/INC007_fix_e1.png)); the group was back to its four members.
2. **Access did not end.** Eight minutes later Liam, still in the same session, could list and read Finance ([screenshot](screenshots/INC007_fix_e3b.png)). His existing SMB session to FS01 still carried the old authorisation.
3. **Close the session on the file server.** `Close-SmbSession` for Liam on FS01 (one session from 10.20.10.101, two open files). The next attempt failed:

   ```text
   PS> dir \\FS01\Departments\Finance
   dir : Could not find a part of the path '\\FS01\Departments\Finance'.
   ```

4. **Clear the client's tickets.** `klist purge` on WKS-002, then the share again ([screenshot](screenshots/INC007_fix_e3c.png)):

   ```text
   PS> klist purge
           Deleting all tickets:
           Ticket(s) purged!
   PS> dir \\FS01\Departments
   Sales
   PS> dir \\FS01\Departments\Finance
   dir : Cannot find path '\\FS01\Departments\Finance' because it does not exist.
   ```

   The last message is Access-Based Enumeration hiding a folder the user cannot open (LL-049).

The prediction before step 3 was that the old Kerberos ticket would reconnect the session and restore access. It did not; why not was not investigated (LL-083). The three steps became the revocation procedure of D-072.

## Validation

| Check | Command / source | Expected | Result |
|---|---|---|---|
| Group membership | `Get-ADGroupMember GG_FINANCE` | Four members, no Liam | PASS |
| Token after a new logon | `whoami /groups` on WKS-002 — [screenshot](screenshots/INC007_after_liam_wks002.png) | `GG_SALES`, `DL_FS_Sales_RW`, `DL_FS_Company_RW` only | PASS |
| Drive mappings | `Get-PSDrive` | `P:` Company, `T:` Sales | PASS |
| Visible departments | `Get-ChildItem \\FS01\Departments` | Sales only | PASS |

## Follow-up

- **D-072:** removing a group membership is not enough to end access at once. For an urgent revocation: remove the membership, close the user's SMB sessions on the file server, and purge the tickets or log the user off.
- **D-073:** with fast logon optimisation, a group change can need a second logon before the local token and drive mappings show it, while network access follows the new tickets at the first logon. Help desk staff should know that "the drive did not change" and "access changed" can both be true.
- **D-047 update:** while Liam was in both groups, a later logon gave him a token with both, but `T:` stayed on Sales ([screenshot](screenshots/INC007_fix_e2.png)).
- **Repository 3:** stale access after a group removal is a detection scenario.
