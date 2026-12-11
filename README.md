# Windows Server 2022 Active Directory Lab

A complete small-business Windows environment built from scratch in VirtualBox: one **Windows Server 2022 domain controller** that provides **Active Directory, DNS, DHCP, file sharing, and Group Policy**, plus a **domain-joined Windows 11 client** used to test everything from an employee's point of view.

Every service was configured, verified with PowerShell, and then tested from the client. That included a test where a user was **correctly denied** access. Along the way I hit 25 real problems, and they're documented in [docs/troubleshooting.md](docs/troubleshooting.md).

> Based on the *Windows Server Administration – End to End Lab* (L2 Series by Wasim (IT)). I adapted it where the guide was wrong or skipped steps; see [Changes from the original guide](#changes-from-the-original-guide).

---

## Skills demonstrated

| Area | What I did |
|---|---|
| **Windows Server** | Installed and configured Server 2022, static IP addressing, roles and features with Server Manager and PowerShell |
| **Active Directory** | Created a new forest (`company.com`), OUs, users, security groups, and group membership |
| **DNS** | Verified AD-integrated forward zones, created a reverse lookup zone and PTR records, diagnosed `nslookup` behavior |
| **DHCP** | Installed and authorized DHCP in AD, built a scope with router/DNS/domain options, confirmed leases |
| **File services** | Created an SMB share, set share and NTFS permissions using least privilege |
| **Group Policy** | Built and linked GPOs to the domain and an OU, fixed GPO precedence (link order), verified with `gpresult` |
| **Client management** | Joined Windows 11 to the domain, tested domain logins, policies, and file access |
| **Monitoring and backup** | `dcdiag`, Event Viewer (System log, Security event 4768), System State backup with `wbadmin` |
| **Troubleshooting** | Diagnosed 25 issues layer by layer (see the troubleshooting log) |

---

## Lab environment

| | |
|---|---|
| **Host** | 2020 Intel MacBook Pro, 16 GB RAM, Oracle VirtualBox |
| **Network** | VirtualBox *Internal Network* `labnet`, isolated with no internet (`192.168.1.0/24`) |
| **Domain** | `company.com` (NetBIOS `COMPANY`) |
| **Software** | Free Microsoft evaluation ISOs: Server 2022 (180 days), Windows 11 Enterprise (90 days) |

| VM | OS | Role | IP | Resources |
|---|---|---|---|---|
| **SRV-DC01** | Windows Server 2022 Standard (Desktop Experience) | Domain controller, DNS, DHCP, file server | `192.168.1.10` (static) | 4 GB RAM, 2 vCPU, 60 GB + 20 GB backup disk |
| **CLIENT-01** | Windows 11 Enterprise | Domain-joined workstation | `192.168.1.50` (from DHCP) | 4 GB RAM, 2 vCPU, 64 GB, TPM 2.0 / EFI |

```
                 VirtualBox Internal Network "labnet" (192.168.1.0/24)
                 ┌───────────────────────────────────────────────┐
   ┌─────────────┴──────────────┐                 ┌──────────────┴─────────────┐
   │ SRV-DC01   192.168.1.10    │  DHCP / DNS /   │ CLIENT-01  192.168.1.50    │
   │ AD DS · DNS · DHCP · SMB   │ ◄─────────────► │ Windows 11, joined to      │
   │ GPOs · Windows Backup      │  Kerberos / SMB │ company.com (John, Mary)   │
   └────────────────────────────┘                 └────────────────────────────┘
```

**Why an isolated network?** The server runs its own DHCP service. On a bridged or NAT network it could hand out addresses to my home network. Each VM was installed and activated on NAT first, because evaluation copies must activate online, and then moved to `labnet`.

---

## Directory design

```
company.com
├── _Departments
│   ├── IT
│   └── HR
├── _Users
│   ├── John   ─┐
│   └── Mary   ─┼─ GPO "User Restrictions" linked here
├── _Groups     │
│   ├── IT-Users  (Global, Security)  ← John
│   └── HR-Users  (Global, Security)  ← Mary
└── Computers
    └── CLIENT-01
```

| Group | `\\SRV-DC01\CompanyData` (NTFS) |
|---|---|
| IT-Users | **Modify** |
| HR-Users | **Read & execute** |
| Administrators / SYSTEM | Full Control |
| *Users (everyone else)* | *Removed: least privilege* |

| GPO | Linked to | Settings |
|---|---|---|
| **Domain Password Policy** (link order 1) | `company.com` | Minimum password length 10, complexity enabled |
| **User Restrictions** | `_Users` OU | Desktop wallpaper from `\\company.com\NETLOGON`, Control Panel blocked |

---

## Build walkthrough

### 1. Install and prepare the server
Installed Server 2022 (Desktop Experience) manually, ran Windows Update, and confirmed activation (`slmgr /dlv` → **Licensed**). Then I renamed it to `SRV-DC01`, set the Eastern time zone, moved it to `labnet`, and gave it a static IP with DNS pointing to itself (`127.0.0.1`). I took a VirtualBox snapshot before every major change.

![Static IP configuration](screenshots/07-static-ip-ipconfig.png)

### 2. Promote to domain controller
Installed **AD DS** and created a new forest, `company.com`.
```powershell
Get-ADDomain | Select-Object DNSRoot, NetBIOSName, PDCEmulator
```
![Domain created](screenshots/09-get-addomain-success.png)

### 3. DNS
AD DS created the forward zones automatically. The guide says the reverse zone is created too, but **it isn't**, so I created `1.168.192.in-addr.arpa` by hand and added the server's PTR record. Forward and reverse lookups both resolve, and querying the IPv4 server directly gives clean output:

![nslookup forward and reverse](screenshots/11-nslookup-clean-ipv4.png)

### 4. OUs, users, and groups
Created OUs, users John and Mary, and the IT-Users and HR-Users security groups, then confirmed membership:
```powershell
Get-ADGroupMember IT-Users | Select-Object Name
Get-ADGroupMember HR-Users | Select-Object Name
```
![Group membership](screenshots/12-groups-and-membership.png)

### 5. DHCP
Installed the role with PowerShell, **authorized it in AD** (a step the guide skips; Windows uses authorization to block rogue DHCP servers), and created `LAN-SCOPE`:

| Setting | Value |
|---|---|
| Range | 192.168.1.50 – 192.168.1.200 (.1–.49 kept for static devices) |
| Option 3 Router | 192.168.1.1 |
| Option 6 DNS | 192.168.1.10 |
| Option 15 Domain | company.com |
| Lease | 8 days (691200 s) |

![DHCP scope and options](screenshots/16-dhcp-option-values.png)

### 6. File share and permissions
Shared `C:\Shares\CompanyData` (with `IT` and `HR` subfolders) using two permission layers:
- **Share permissions:** `Authenticated Users` Full Control (`Everyone` removed). This layer is left open on purpose so NTFS makes the decisions.
- **NTFS permissions:** inheritance disabled, the inherited `Users` entries removed, IT-Users **Modify**, HR-Users **Read**.

![Share and NTFS permissions](screenshots/18-share-and-ntfs-permissions.png)

### 7. Group Policy
I split the guide's single GPO into two, so the Control Panel block applies to employees and not to the administrator account. The password policy at first didn't take effect, because the built-in Default Domain Policy had higher precedence. Moving my GPO to **link order 1** fixed it:

| Before (MinPasswordLength 7) | After (MinPasswordLength 10) |
|---|---|
| ![Before](screenshots/19-troubleshoot-gpo-precedence-before.png) | ![After](screenshots/20-gpo-precedence-fixed.png) |

### 8. Windows 11 client
Built CLIENT-01, activated it, then moved it to `labnet`. It got its address from **my** DHCP server, resolved the domain, and joined `company.com`:

| DHCP lease from SRV-DC01 | Domain join |
|---|---|
| ![DHCP lease](screenshots/24-client-dhcp-lease.png) | ![Welcome to company.com](screenshots/26-client-domain-join-welcome.png) |

Server-side confirmation: the computer account exists in AD and the lease is active.

![Get-ADComputer and DHCP lease](screenshots/27-server-adcomputer-dhcp-lease.png)

---

## Testing: does it work for real users?

| Test | User | Expected | Result |
|---|---|---|---|
| GPO wallpaper applied | John | NETLOGON image | ✅ |
| Control Panel blocked | John | "Restrictions in effect" | ✅ |
| `gpresult /r` | John | *User Restrictions* applied, member of IT-Users | ✅ |
| Create file in `\\SRV-DC01\CompanyData\IT` | John (IT-Users, Modify) | Allowed | ✅ |
| Open John's file | Mary (HR-Users, Read) | Allowed | ✅ |
| Create a file | Mary (HR-Users, Read) | **Access denied** | ✅ Denied |

| GPO applied | John can write | Mary is denied |
|---|---|---|
| ![GPO](screenshots/32-gpo-wallpaper-and-control-panel-blocked.png) | ![John](screenshots/33-john-creates-file-it-share.png) | ![Mary](screenshots/34-mary-access-denied.png) |

Mary's "Access Denied" is the most important result: it shows least privilege actually being enforced, not just configured.

---

## Monitoring and backup

- **`dcdiag /q`**: every test passed except **DFSREvent**, which flags warning events logged while SYSVOL was first being set up on a brand-new DC. SYSVOL itself was working, since clients received GPOs and NETLOGON files.
- **System log**: reviewed Critical and Error events. Event **7043** (a service didn't stop during shutdown) explained why the server kept hanging on shutdown.
- **Security log**: Event **4768** (Kerberos ticket requested) recorded on the DC for domain logins, which is the same data a SIEM watches for password-guessing attacks.
- **Backup**: added a dedicated 20 GB virtual disk (E:) and ran a **System State backup** (AD database, SYSVOL, registry):

```powershell
Initialize-Disk -Number 1 -PartitionStyle GPT
New-Partition -DiskNumber 1 -DriveLetter E -UseMaximumSize
Format-Volume -DriveLetter E -FileSystem NTFS -NewFileSystemLabel Backup
Install-WindowsFeature Windows-Server-Backup
wbadmin start systemstatebackup -backupTarget:E: -quiet
wbadmin get versions
```
![Backup completed](screenshots/40-backup-success.png)

---

## Troubleshooting highlights

The full log of 25 issues is in **[docs/troubleshooting.md](docs/troubleshooting.md)**. Three that taught me the most:

1. **Black desktop instead of the GPO wallpaper.** I checked one layer at a time: `gpresult /r` showed the GPO *had* applied, `Test-Path` showed the client couldn't find the image, and `Get-ChildItem` revealed the real filename was `wallpaper.jpg.jpg`, because Explorer hides extensions. After renaming it, the wallpaper applied.
   ![Wallpaper fix](screenshots/30-troubleshoot-wallpaper-jpg-jpg-fixed.png)
2. **Password policy not applying.** `Get-GPInheritance` listed the Default Domain Policy *before* my GPO, so the built-in policy was winning. Changing the link order fixed it.
3. **"The server is not operational" during promotion.** The wizard defaulted to *Add a domain controller to an existing domain*, but there was no existing domain to contact. I selected **Add a new forest**.

---

## Changes from the original guide

| Guide says | What I did | Why |
|---|---|---|
| Reverse lookup zone is created automatically | Created it manually | AD DS doesn't create it |
| Install DHCP and create a scope | Also **authorized** DHCP in AD | The scope won't serve clients until the server is authorized |
| Share at `D:\Shares\CompanyData` | `C:\Shares\CompanyData` | D: is the CD drive in this VM |
| One GPO (passwords, wallpaper, Control Panel) linked to the domain | Two GPOs: passwords at domain level, user restrictions on the `_Users` OU | Linking the Control Panel block domain-wide would also lock out Administrator |
| Back up AD DS with `wbadmin` | Added a dedicated backup disk first | System State backups need a target separate from the system volume |
| Single flat network | Isolated `labnet` network, activate on NAT first | Keeps the lab DHCP off the home network; eval licenses need internet to activate |

---

## Repository contents

```
├── README.md               ← this file
├── docs/troubleshooting.md ← all 25 issues: symptom, cause, fix
├── scripts/verify-lab.ps1  ← read-only health checks for the server
└── screenshots/            ← 41 screenshots, numbered in build order
```

## What I'd add next
- A second domain controller to see AD and SYSVOL (DFSR) replication working
- Folder-level permissions so IT and HR each control only their own subfolder
- Account lockout policy, plus forwarding Security events (4625/4740) to a SIEM such as Wazuh, building on my [Suricata IDS lab](https://github.com/oma576/suricata-ids-homelab)
- Automating the whole build with a PowerShell script

---

*Lab environment only: evaluation software on an isolated virtual network. No real credentials appear in this repository.*
