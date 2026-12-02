# Phase 12 — SMB shares, NTFS permissions and AGDLP: validation

**Date:** 2026-10-30 · **Hosts:** FS01 (shares), DC01 (groups, GPO) · **Validated from:** WKS-001 as `PAKNAOO\Administrator`, and in the sessions of three standard users: `fiona.grant` (Finance), `liam.murray` (Sales), `james.whitfield` (Management)

## Checks

| # | Check | Command / source | Expected | Result |
|---|---|---|---|---|
| 1 | Group script | `scripts/12-New-FileShareGroups.ps1` on WKS-001 — [screenshot](screenshots/phase12_scripts_run.png) | 8 domain local groups, 13 nestings, `Done.` | PASS |
| 2 | Share script | `Invoke-Command -ComputerName fs01 -FilePath scripts/12-New-FileShares.ps1` — [screenshot](screenshots/phase12_scripts_run.png) | FS-FileServer installed, 9 folders, 9 ACLs, 2 shares, `Done.` | PASS |
| 3 | Domain local groups | `Get-ADGroup -Filter "Name -like 'DL_FS_*'"` — [screenshot](screenshots/phase12_admin_validation_1.png) | 8 groups, DomainLocal, Security | PASS |
| 4 | Nesting GG → DL | `Get-ADGroupMember` — [screenshot](screenshots/phase12_admin_validation_1.png) | Company_RW ← six `GG_*`; Finance_RW ← GG_FINANCE; Finance_RO ← GG_MANAGEMENT | PASS — the other department groups from the script output (check 1) |
| 5 | Shares and ABE | `Get-SmbShare -Name Company, Departments` — [screenshot](screenshots/phase12_admin_validation_2.png) | Paths on `D:\Shares`, `FolderEnumerationMode : AccessBased` | PASS |
| 6 | Share permissions | `Get-SmbShareAccess` — [screenshot](screenshots/phase12_admin_validation_2.png) | Authenticated Users Change, Administrators Full | PASS |
| 7 | NTFS permissions | `icacls` on Shares, Company, Departments, Finance, Sales — [screenshot](screenshots/phase12_admin_validation_2.png) | As the model in D-043 and D-045 | PASS — see open issue 1 |
| 8 | SMB rules on FS01 | `Get-NetFirewallRule -PolicyStore ActiveStore`, local port 445 — [screenshot](screenshots/phase12_admin_validation_2.png) | An enabled inbound Allow rule for SMB | PASS — two rules, see note |
| 9 | SMB from WKS-001 | `Test-NetConnection fs01 -Port 445` — [screenshot](screenshots/phase12_admin_validation_3.png) | `TcpTestSucceeded : True` | PASS |
| 10 | GPO created and linked | `New-GPO`, `New-GPLink` to `OU=Users` | Link enabled | PASS — link order 2 |
| 11 | Drive maps in the GPO | GPMC — [screenshot](screenshots/phase12_gpo_drivemaps_list.png); `Get-GPOReport -ReportType Xml` — [screenshot](screenshots/phase12_gpo_drivemaps_ilt_check.png), [report](reports/phase12_gpo_drive_mappings.html) | P: without a filter; six T: items, each targeted at the matching `GG_*`; action Update | PASS |
| 12 | User GPOs | `gpresult /r /user <user> /scope user` for the three users | GPO-USR-Screen-Lock and GPO-USR-Drive-Mappings | PASS (3 of 3) |
| 13 | AGDLP in the logon token | `whoami /groups` — [Fiona](screenshots/phase12_fiona_tests.png), [James](screenshots/phase12_management_finance_readonly.png) | `GG_<dept>` and the matching `DL_FS_*` groups | PASS — Liam recorded, not captured |
| 14 | Drive mappings | `Get-SmbMapping` — [Fiona](screenshots/phase12_fiona_tests.png), [James](screenshots/phase12_management_finance_readonly.png) | P: `\\FS01\Company`; T: own department | PASS — Liam recorded, not captured |
| 15 | Write to own department and Company | Fiona: `New-Item T:\…`, `New-Item P:\…` — [screenshot](screenshots/phase12_fiona_tests.png), [Explorer](screenshots/phase12_fiona_explorer_finance.png) | Files created | PASS |
| 16 | Department folder protected | Fiona: `Rename-Item \\FS01\Departments\Finance …` — [screenshot](screenshots/phase12_fiona_tests_2.png) | Access denied | PASS |
| 17 | ABE listing | `Get-ChildItem \\FS01\Departments` | Only folders the user can open | PASS — Fiona: Finance ([screenshot](screenshots/phase12_fiona_tests.png)); James: Finance, Management ([screenshot](screenshots/phase12_management_finance_readonly.png)); Liam: Sales (recorded, not captured) |
| 18 | Read without write (RO) | James: `Get-Content …\Finance\fiona_test.txt`, `New-Item …\Finance\james_test.txt` — [screenshot](screenshots/phase12_management_finance_readonly.png) | Read OK; write denied | PASS |
| 19 | No access across departments (ABE on) | Fiona → Sales with PowerShell ([screenshot](screenshots/phase12_fiona_tests_2.png)); Liam → Finance with `dir` ([screenshot](screenshots/phase12_liam_finance_dir_abe_on.png)) and Explorer ([screenshot](screenshots/phase12_liam_finance_explorer_abe_on.png)) | No access | PASS — `Cannot find path`, `File Not Found`, `0x80004005 Unspecified error`; see note |
| 20 | NTFS denial with ABE off (control test) | ABE disabled on Departments for the test, new logon as Liam; `dir \\FS01\Departments`, Explorer → Finance — [screenshot](screenshots/phase12_access_denied_abe_off.png) | All six folders listed; Finance refused | PASS — *You do not have permission to access \\FS01\Departments\Finance* |
| 21 | ABE restored | `(Get-SmbShare Departments).FolderEnumerationMode` | `AccessBased` | PASS |
| 22 | Owner of user files | `Get-Acl` on FS01 for the test files | `PAKNAOO\fiona.grant` | PASS (2 files) |
| 23 | Standard user cannot manage FS01 | Liam: `Invoke-Command -ComputerName fs01` from WKS-001 | Refused | PASS — `Access is denied` from WinRM, from the allowed source address; recorded, not captured |

**Note on check 8:** FS01 has two enabled inbound rules for port 445: *File and Printer Sharing (Restrictive) (SMB-In)* on the Domain profile and *File Server Remote Management (SMB-In)* on any profile. The builder reports that both accept any remote address; the output here does not show the address filters. Limiting SMB to clients in USERS is done on OPNsense in Phase 13.

**Note on check 19:** with ABE on, a user without access gets no "access denied". PowerShell reports `Cannot find path … because it does not exist`, Explorer shows a network error (`0x80004005 Unspecified error`) and offers network diagnostics, and `dir` prints `Directory of \\FS01\Departments` — the parent — followed by `File Not Found`, because the folder is not listed at all. The control test (check 20) shows the difference: with ABE off, `dir` prints `Directory of \\FS01\Departments\Finance` and then `File Not Found`, and only Explorer reports a permission problem in words (LL-049).

**Note on check 20:** the first attempt with ABE off still hid the folders, because Liam had an open SMB connection to the share from the T: mapping. The change was visible only after a new logon (LL-050). ABE was restored afterwards (check 21).

**Note on check 23:** this command was run by mistake in Liam's window, while ABE was being restored. The refusal is still valid evidence that a standard user cannot use WinRM on FS01, even from the address the firewall allows (LL-053).

**Evidence not captured:** Liam's own token, mappings and ABE listing (checks 13, 14, 17), the PowerShell variant of check 19 for Liam, and check 23 are recorded in the build notes and the users' transcripts, which are kept in `evidence-raw/` only. Fiona's and James's tests are captured in full.

## Open issues

1. **Extra explicit Administrators entry — RESOLVED in Phase 14 (2026-12-02).** `D:\Shares\Company`, `D:\Shares\Departments` and each department folder carry `BUILTIN\Administrators:(F)` without `(I)` — an explicit entry for this folder only, which the script does not add. The likely cause: the folders were created while `D:\` still applied its default `CREATOR OWNER` entry, and Windows turned that entry into an explicit one for the folder's owner (Administrators). This is plausible but not confirmed. It does not widen access, because Administrators already have Full Control through inheritance. To confirm: `icacls D:\` (look for `CREATOR OWNER`) and `(Get-Acl D:\Shares\Company).Owner` on FS01.

   *Resolution:* `D:\` has `CREATOR OWNER:(OI)(CI)(IO)(F)` and the folders' owner is `BUILTIN\Administrators`. A test folder on FS01 reproduced the entry and showed that disabling inheritance on the parent afterwards does not remove it (LL-077). The entry was removed from the eight folders; the inherited Full Control for Administrators remains and both shares are reachable (D-068, [Phase 14 validation](../phase-14-delegation-laps/validation.md)).

## Output

From WKS-001 (prompts shortened):

```text
PS> & C:\Scripts\12-New-FileShareGroups.ps1
& : File C:\Scripts\12-New-FileShareGroups.ps1 cannot be loaded because running scripts is disabled on this system.
PS> Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
PS> Unblock-File C:\Scripts\12-*.ps1
PS> & C:\Scripts\12-New-FileShareGroups.ps1
=== Domain local groups ===
[+] GRP  DL_FS_Company_RW
[+] GRP  DL_FS_Management_RW
[+] GRP  DL_FS_Finance_RW
[+] GRP  DL_FS_Sales_RW
[+] GRP  DL_FS_Operations_RW
[+] GRP  DL_FS_HR_RW
[+] GRP  DL_FS_IT_RW
[+] GRP  DL_FS_Finance_RO
=== Nesting GG -> DL ===
[+] MBR  GG_MANAGEMENT -> DL_FS_Company_RW
[+] MBR  GG_MANAGEMENT -> DL_FS_Management_RW
…  (one pair for each department)
[+] MBR  GG_IT -> DL_FS_Company_RW
[+] MBR  GG_IT -> DL_FS_IT_RW
[+] MBR  GG_MANAGEMENT -> DL_FS_Finance_RO
Done.

PS> Invoke-Command -ComputerName fs01 -FilePath C:\Scripts\12-New-FileShares.ps1
=== File Server role ===
[+] FS-FileServer installed
=== Folders ===
[+] DIR  D:\Shares
…  (9 folders)
=== NTFS ===
[+] ACL  D:\Shares
…  (9 folders)
=== SMB shares ===
[+] SHR  \\FS01\Company
[+] SHR  \\FS01\Departments
Done.

PS> Get-ADGroupMember DL_FS_Company_RW | Select-Object Name
GG_IT  GG_HR  GG_OPERATIONS  GG_SALES  GG_FINANCE  GG_MANAGEMENT
PS> Get-ADGroupMember DL_FS_Finance_RW | Select-Object Name
GG_FINANCE
PS> Get-ADGroupMember DL_FS_Finance_RO | Select-Object Name
GG_MANAGEMENT

PS> Invoke-Command -ComputerName fs01 -ScriptBlock { Get-SmbShare …; Get-SmbShareAccess …; icacls …; Get-NetFirewallRule … }
Name        Path                  FolderEnumerationMode
Company     D:\Shares\Company     AccessBased
Departments D:\Shares\Departments AccessBased

Company      BUILTIN\Administrators            Allow Full
Company      NT AUTHORITY\Authenticated Users  Allow Change
Departments  BUILTIN\Administrators            Allow Full
Departments  NT AUTHORITY\Authenticated Users  Allow Change

D:\Shares NT AUTHORITY\SYSTEM:(OI)(CI)(F)
          BUILTIN\Administrators:(OI)(CI)(F)

D:\Shares\Company BUILTIN\Administrators:(F)
                  PAKNAOO\DL_FS_Company_RW:(RX,WD,AD)
                  PAKNAOO\DL_FS_Company_RW:(OI)(CI)(IO)(M)
                  NT AUTHORITY\SYSTEM:(I)(OI)(CI)(F)
                  BUILTIN\Administrators:(I)(OI)(CI)(F)

D:\Shares\Departments NT AUTHORITY\Authenticated Users:(RX)
                      BUILTIN\Administrators:(F)
                      NT AUTHORITY\SYSTEM:(I)(OI)(CI)(F)
                      BUILTIN\Administrators:(I)(OI)(CI)(F)

D:\Shares\Departments\Finance BUILTIN\Administrators:(F)
                              PAKNAOO\DL_FS_Finance_RW:(RX,WD,AD)
                              PAKNAOO\DL_FS_Finance_RW:(OI)(CI)(IO)(M)
                              PAKNAOO\DL_FS_Finance_RO:(OI)(CI)(RX)
                              NT AUTHORITY\SYSTEM:(I)(OI)(CI)(F)
                              BUILTIN\Administrators:(I)(OI)(CI)(F)

D:\Shares\Departments\Sales BUILTIN\Administrators:(F)
                            PAKNAOO\DL_FS_Sales_RW:(RX,WD,AD)
                            PAKNAOO\DL_FS_Sales_RW:(OI)(CI)(IO)(M)
                            NT AUTHORITY\SYSTEM:(I)(OI)(CI)(F)
                            BUILTIN\Administrators:(I)(OI)(CI)(F)

DisplayName                                     Profile Action
File Server Remote Management (SMB-In)          Any     Allow
File and Printer Sharing (Restrictive) (SMB-In) Domain  Allow

PS> Test-NetConnection fs01 -Port 445 | Select-Object RemoteAddress, TcpTestSucceeded
RemoteAddress TcpTestSucceeded
10.20.20.20               True

PS> New-GPO -Name "GPO-USR-Drive-Mappings" -Comment "P: Company for all staff, T: department share via item-level targeting"
PS> New-GPLink -Name "GPO-USR-Drive-Mappings" -Target "OU=Users,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test" -LinkEnabled Yes
DisplayName : GPO-USR-Drive-Mappings
Enabled     : True
Enforced    : False
Target      : OU=Users,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test
Order       : 2

PS> [xml]$x = Get-GPOReport -Name "GPO-USR-Drive-Mappings" -ReportType Xml
PS> $x.GPO.User.ExtensionData.Extension.DriveMapSettings.Drive | ForEach-Object { … } | Format-Table -AutoSize
Letter Path                          Label      Action Group
P      \\FS01\Company                Company    U
T      \\FS01\Departments\Finance    Finance    U      PAKNAOO\GG_FINANCE
T      \\FS01\Departments\HR         HR         U      PAKNAOO\GG_HR
T      \\FS01\Departments\IT         IT         U      PAKNAOO\GG_IT
T      \\FS01\Departments\Management Management U      PAKNAOO\GG_MANAGEMENT
T      \\FS01\Departments\Operations Operations U      PAKNAOO\GG_OPERATIONS
T      \\FS01\Departments\Sales      Sales      U      PAKNAOO\GG_SALES

PS> 'fiona.grant','liam.murray','james.whitfield' | ForEach-Object { gpresult /r /user "PAKNAOO\$_" /scope user | Select-String 'CN=|GPO-' }
    CN=Fiona Grant,OU=Finance,OU=Users,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test
        GPO-USR-Screen-Lock
        GPO-USR-Drive-Mappings
    CN=Liam Murray,OU=Sales,OU=Users,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test
        GPO-USR-Screen-Lock
        GPO-USR-Drive-Mappings
    CN=James Whitfield,OU=Management,OU=Users,OU=PAKNAOO,DC=ad,DC=paknaoo,DC=test
        GPO-USR-Screen-Lock
        GPO-USR-Drive-Mappings

PS> Invoke-Command -ComputerName fs01 -ScriptBlock { (Get-SmbShare Departments).FolderEnumerationMode }
AccessBased

PS> Invoke-Command -ComputerName fs01 -ScriptBlock {
    Get-ChildItem D:\Shares -Recurse -File | ForEach-Object { '{0}  ->  {1}' -f $_.FullName, (Get-Acl $_.FullName).Owner }
}
D:\Shares\Company\fiona_company_test.txt  ->  PAKNAOO\fiona.grant
D:\Shares\Departments\Finance\fiona_test.txt  ->  PAKNAOO\fiona.grant
```

In the users' sessions on WKS-001 (from the screenshots, prompts shortened):

```text
PS> whoami /groups | Select-String 'GG_|DL_FS'            # fiona.grant
PAKNAOO\GG_FINANCE         Group
PAKNAOO\DL_FS_Finance_RW   Alias  … Local Group
PAKNAOO\DL_FS_Company_RW   Alias  … Local Group
PS> Get-SmbMapping | Select-Object LocalPath, RemotePath, Status
P:  \\FS01\Company               OK
T:  \\FS01\Departments\Finance   OK
PS> New-Item T:\fiona_test.txt -Value "Finance write test"
T:\fiona_test.txt
PS> New-Item P:\fiona_company_test.txt -Value "Company write test"
P:\fiona_company_test.txt
PS> Get-ChildItem \\FS01\Departments | Select-Object Name
Finance
PS> Rename-Item \\FS01\Departments\Finance Finance_renamed
Rename-Item : Access to the path '\\FS01\Departments\Finance' is denied.
PS> Get-ChildItem \\FS01\Departments\Sales
Get-ChildItem : Cannot find path '\\FS01\Departments\Sales' because it does not exist.

PS> whoami /groups | Select-String 'GG_|DL_FS'            # james.whitfield
PAKNAOO\GG_MANAGEMENT        Group
PAKNAOO\DL_FS_Management_RW  Alias  … Local Group
PAKNAOO\DL_FS_Finance_RO     Alias  … Local Group
PAKNAOO\DL_FS_Company_RW     Alias  … Local Group
PS> Get-SmbMapping | Select-Object LocalPath, RemotePath, Status
P:  \\FS01\Company                  OK
T:  \\FS01\Departments\Management   OK
PS> Get-ChildItem \\FS01\Departments | Select-Object Name
Finance
Management
PS> Get-Content \\FS01\Departments\Finance\fiona_test.txt
Finance write test
PS> New-Item \\FS01\Departments\Finance\james_test.txt -Value "should fail"
New-Item : Access to the path '\\FS01\Departments\Finance\james_test.txt' is denied.

PS> cmd /c dir \\FS01\Departments\Finance                 # liam.murray, ABE on
 Directory of \\FS01\Departments
File Not Found

PS> whoami                                                # liam.murray, ABE off, new logon
paknaoo\liam.murray
PS> cmd /c dir \\FS01\Departments
30/10/2026  10:00    <DIR>          Finance
30/10/2026  09:03    <DIR>          HR
30/10/2026  09:03    <DIR>          IT
30/10/2026  09:03    <DIR>          Management
30/10/2026  09:03    <DIR>          Operations
30/10/2026  09:03    <DIR>          Sales
PS> cmd /c dir \\FS01\Departments\Finance
 Directory of \\FS01\Departments\Finance
File Not Found
```
