# Phase 07 — OUs, groups and users: validation

**Date:** 2026-10-22 · **Host:** DC01 · **Script:** [`scripts/07-New-ADStructure.ps1`](../../scripts/07-New-ADStructure.ps1)

## Checks

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | DC health before changes | `dcdiag /q` — [screenshot](screenshots/phase07_dc01_dcdiag_clean.png) | No output (no failed tests) | PASS — closes Phase 05 check 13 |
| 2 | Script completed | `.\07-New-ADStructure.ps1` — [screenshot](screenshots/phase07_script_run.png) | `Redirection was successful.`, `Done.` | PASS |
| 3 | OU structure | `Get-ADOrganizationalUnit -Properties CanonicalName` | 17 OUs under `PAKNAOO` as designed | PASS — 17 |
| 4 | Standard users | `(Get-ADUser -SearchBase "OU=Users,…").Count` | 25 | PASS — 25 |
| 5 | Users per department | `Group-Object Department` | Management 2, Finance 4, Sales 6, Operations 6, HR 3, IT 4 | PASS |
| 6 | Groups | `Get-ADGroup -SearchBase "OU=Groups,…"` | 7 global security groups, 1 universal distribution group | PASS — 8 |
| 7 | Department membership | `Get-ADGroupMember GG_FINANCE` | The 4 Finance users | PASS |
| 8 | All-staff list | `(Get-ADGroupMember DG_ALL_STAFF).Count` | 25 | PASS — 25 |
| 9 | Admin accounts hold no privileges | `Get-ADUser -SearchBase "OU=Admin Accounts,…" -Properties MemberOf` | 4 accounts, enabled, 0 groups | PASS |
| 10 | Leaver account in its post-offboarding state | `Get-ADUser -SearchBase "OU=Disabled Objects,…" -Properties MemberOf` | `peter.dunn`, disabled, 0 groups | PASS |
| 11 | OUs protected from accidental deletion | OUs with `ProtectedFromAccidentalDeletion = False` | 0 | PASS — 0 |
| 12 | Default location for new computers | `(Get-ADDomain).ComputersContainer` | `OU=Workstations,OU=Computers,OU=PAKNAOO,…` | PASS |

Checks 3–12 are shown in one console [screenshot](screenshots/phase07_validation.png).

**Note on check 9:** `MemberOf` does not list the primary group, so 0 means the accounts are members of Domain Users only. This is the intended state until delegation in Phase 14 (D-019).

**Note on check 10:** the script creates `peter.dunn` directly in the state an offboarded account should be in: disabled, in Disabled Objects, with no group membership. It does not perform the offboarding steps on an active account; that procedure is exercised in the incident scenarios.

**Note on the script:** the script sets attributes (UPN, Title, Company), *change password at next logon* and initial passwords that are not shown by the checks above. Department is validated by check 5; the other settings take visible effect at the first logon in Phase 09.

## Output

```text
PS> dcdiag /q
PS>

PS> .\07-New-ADStructure.ps1
...
=== Leaver ===
[+] USR  peter.dunn

=== Computers container ===
Redirection was successful.

Done.

PS> $root = "OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test"
PS> Get-ADOrganizationalUnit -Filter * -SearchBase $root -Properties CanonicalName | Sort-Object CanonicalName | Select-Object CanonicalName

CanonicalName
-------------
ad.paknaoo.test/PAKNAOO
ad.paknaoo.test/PAKNAOO/Admin Accounts
ad.paknaoo.test/PAKNAOO/Computers
ad.paknaoo.test/PAKNAOO/Computers/Servers
ad.paknaoo.test/PAKNAOO/Computers/Workstations
ad.paknaoo.test/PAKNAOO/Disabled Objects
ad.paknaoo.test/PAKNAOO/Groups
ad.paknaoo.test/PAKNAOO/Groups/Distribution
ad.paknaoo.test/PAKNAOO/Groups/Security
ad.paknaoo.test/PAKNAOO/Service Accounts
ad.paknaoo.test/PAKNAOO/Users
ad.paknaoo.test/PAKNAOO/Users/Finance
ad.paknaoo.test/PAKNAOO/Users/HR
ad.paknaoo.test/PAKNAOO/Users/IT
ad.paknaoo.test/PAKNAOO/Users/Management
ad.paknaoo.test/PAKNAOO/Users/Operations
ad.paknaoo.test/PAKNAOO/Users/Sales

PS> (Get-ADOrganizationalUnit -Filter * -SearchBase $root).Count
17
PS> (Get-ADUser -Filter * -SearchBase "OU=Users,$root").Count
25

PS> Get-ADUser -Filter * -SearchBase "OU=Users,$root" -Properties Department | Group-Object Department | Select-Object Name, Count

Name       Count
----       -----
Management     2
Finance        4
Sales          6
Operations     6
HR             3
IT             4

PS> Get-ADGroup -Filter * -SearchBase "OU=Groups,$root" | Sort-Object Name | Select-Object Name, GroupScope, GroupCategory

Name           GroupScope GroupCategory
----           ---------- -------------
DG_ALL_STAFF    Universal  Distribution
GG_FINANCE         Global      Security
GG_HR              Global      Security
GG_IT              Global      Security
GG_IT_HELPDESK     Global      Security
GG_MANAGEMENT      Global      Security
GG_OPERATIONS      Global      Security
GG_SALES           Global      Security

PS> Get-ADGroupMember GG_FINANCE | Select-Object SamAccountName

SamAccountName
--------------
fiona.grant
david.okafor
priya.shah
thomas.reid

PS> (Get-ADGroupMember DG_ALL_STAFF).Count
25

PS> Get-ADUser -Filter * -SearchBase "OU=Admin Accounts,$root" -Properties MemberOf | Select-Object SamAccountName, Enabled, @{n='Groups';e={($_.MemberOf | Measure-Object).Count}}

SamAccountName      Enabled Groups
--------------      ------- ------
adm-jamie.robertson    True      0
adm-sophie.clarke      True      0
adm-ewan.campbell      True      0
adm-nadia.kowalski     True      0

PS> Get-ADUser -Filter * -SearchBase "OU=Disabled Objects,$root" -Properties MemberOf | Select-Object SamAccountName, Enabled, @{n='Groups';e={($_.MemberOf | Measure-Object).Count}}

SamAccountName Enabled Groups
-------------- ------- ------
peter.dunn       False      0

PS> (Get-ADOrganizationalUnit -Filter * -SearchBase $root -Properties ProtectedFromAccidentalDeletion | Where-Object { -not $_.ProtectedFromAccidentalDeletion }).Count
0

PS> (Get-ADDomain).ComputersContainer
OU=Workstations,OU=Computers,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test
```
