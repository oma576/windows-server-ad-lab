# Build Guide

Every phase of the lab in order, with the commands I used and screenshots of the results. For the plain-English overview, see the [main README](../README.md). For every problem I hit along the way, see [troubleshooting.md](troubleshooting.md).

**Contents**
1. [Install and prepare the server](#1-install-and-prepare-the-server)
2. [Promote to domain controller](#2-promote-to-domain-controller)
3. [DNS](#3-dns)
4. [OUs, users, and groups](#4-ous-users-and-groups)
5. [DHCP](#5-dhcp)
6. [File share and permissions](#6-file-share-and-permissions)
7. [Group Policy](#7-group-policy)
8. [Windows 11 client and domain join](#8-windows-11-client-and-domain-join)
9. [Testing as employees](#9-testing-as-employees)
10. [Monitoring and backup](#10-monitoring-and-backup)

---

## Environment

| VM | OS | Role | IP | Resources |
|---|---|---|---|---|
| **SRV-DC01** | Windows Server 2022 Standard (Desktop Experience) | DC, DNS, DHCP, file server | `192.168.1.10` (static) | 4 GB RAM, 2 vCPU, 60 GB + 20 GB backup disk |
| **CLIENT-01** | Windows 11 Enterprise | Domain-joined workstation | `192.168.1.50` (DHCP) | 4 GB RAM, 2 vCPU, 64 GB, TPM 2.0 / EFI |

- **Network:** VirtualBox *Internal Network* `labnet` (`192.168.1.0/24`), isolated with no internet.
- **Why isolated:** the server runs its own DHCP service, which must not hand out addresses on my home network.
- **Activation:** evaluation copies must activate online, so each VM was installed on NAT, activated, and then moved to `labnet`.

---

## 1. Install and prepare the server

1. Created the VM with **unattended installation turned off**, so I chose the edition myself: *Standard Evaluation (Desktop Experience)*.
2. Installed VirtualBox Guest Additions and ran Windows Update.
3. Confirmed activation:
   ```powershell
   slmgr /dlv      # License Status: Licensed
   ```
   ![Activation licensed](../screenshots/04-activation-licensed.png)
4. Renamed the server to `SRV-DC01` and set the Eastern time zone. Domain logins fail if clocks are more than 5 minutes apart.
5. Moved the adapter from NAT to the **Internal Network `labnet`**.

   ![Internal network labnet](../screenshots/06-internal-network-labnet.png)
6. Set a static IP. The server is its own DNS server, so DNS points to itself:

   | IP | Mask | Gateway | DNS |
   |---|---|---|---|
   | 192.168.1.10 | 255.255.255.0 | 192.168.1.1 | 127.0.0.1 |

   ![Static IP](../screenshots/07-static-ip-ipconfig.png)

Before each major phase I took a VirtualBox snapshot: `Clean install - activated`, `Before AD DS`, `DNS done`, and so on.

---

## 2. Promote to domain controller

1. **Add Roles and Features → Active Directory Domain Services.**
2. **Promote this server to a domain controller → Add a new forest → `company.com`.** I set a DSRM recovery password, and the server restarted.
3. Verified:
   ```powershell
   Get-ADDomain | Select-Object DNSRoot, NetBIOSName, PDCEmulator
   ```
   ![Get-ADDomain](../screenshots/09-get-addomain-success.png)

---

## 3. DNS

- AD DS created the forward zones `company.com` and `_msdcs.company.com` automatically.
- It did **not** create the reverse zone, even though the guide says it does. I created a **Primary, AD-integrated** reverse zone for `192.168.1` (`1.168.192.in-addr.arpa`) and enabled the PTR record on the server's A record.

```powershell
nslookup company.com 192.168.1.10
nslookup 192.168.1.10
```
![nslookup clean](../screenshots/11-nslookup-clean-ipv4.png)

Plain `nslookup` showed "DNS request timed out / Server: UnKnown" first, because it tries to name the IPv6 DNS server `::1` before answering. Querying `192.168.1.10` directly uses the new reverse zone and gives clean output.

---

## 4. OUs, users, and groups

| OU | Contents |
|---|---|
| `_Departments` | `IT`, `HR` (sub-OUs) |
| `_Users` | John, Mary |
| `_Groups` | `IT-Users`, `HR-Users` (Global, Security) |

The underscore keeps my OUs sorted above the built-in containers. Permissions are granted to **groups**, never to individual users, so onboarding someone only means adding them to the right group.

```powershell
Get-ADGroupMember IT-Users | Select-Object Name   # John
Get-ADGroupMember HR-Users | Select-Object Name   # Mary
```
![Groups](../screenshots/12-groups-and-membership.png)

![ADUC](../screenshots/13-aduc-users-ou.png)

---

## 5. DHCP

1. Installed the role:
   ```powershell
   Install-WindowsFeature DHCP -IncludeManagementTools
   ```
2. **Authorized** the server in Active Directory with *Complete DHCP configuration*. A DHCP server in a domain won't lease addresses until it's authorized, which protects against rogue DHCP servers.
3. Created `LAN-SCOPE`:

   | Setting | Value | Why |
   |---|---|---|
   | Range | 192.168.1.50 – .200 | .1–.49 kept for fixed devices (gateway, server, printers) |
   | Option 3 Router | 192.168.1.1 | Where traffic leaves the network |
   | Option 6 DNS | 192.168.1.10 | How clients find the domain |
   | Option 15 Domain | company.com | The client's DNS suffix |
   | Lease | 8 days (691200 s) | Typical for office desktops |

```powershell
Get-DhcpServerInDC
Get-DhcpServerv4Scope
Get-DhcpServerv4OptionValue -ScopeId 192.168.1.0
```
![DHCP authorized and scope active](../screenshots/15-dhcp-authorized-scope-active.png)

![DHCP options](../screenshots/16-dhcp-option-values.png)

---

## 6. File share and permissions

Created `C:\Shares\CompanyData` with `IT` and `HR` subfolders:
```powershell
New-Item -Path C:\Shares\CompanyData\IT -ItemType Directory -Force
New-Item -Path C:\Shares\CompanyData\HR -ItemType Directory -Force
```

Windows checks **two permission layers** for network access, and the stricter one wins:

| Layer | Setting | Reason |
|---|---|---|
| **Share** | `Everyone` removed; `Authenticated Users` Full Control | Left open on purpose so NTFS does the real control |
| **NTFS** | Inheritance disabled; inherited `Users` removed; **IT-Users Modify**, **HR-Users Read & execute**; Administrators/SYSTEM Full Control | Least privilege: only named groups get in |

```powershell
Get-SmbShareAccess -Name CompanyData
(Get-Acl C:\Shares\CompanyData).Access | Format-Table IdentityReference, FileSystemRights, AccessControlType
```
![Share and NTFS permissions](../screenshots/18-share-and-ntfs-permissions.png)

---

## 7. Group Policy

The guide puts every setting in one GPO linked to the whole domain. That would block Control Panel for the **administrator** too, so I split it into two:

| GPO | Linked to | Settings |
|---|---|---|
| **Domain Password Policy** | `company.com` (link order **1**) | Minimum password length 10, complexity on |
| **User Restrictions** | `_Users` OU | Wallpaper `\\company.com\NETLOGON\wallpaper.jpg`; *Prohibit access to Control Panel and PC settings* |

The wallpaper lives in **NETLOGON** (`C:\Windows\SYSVOL\sysvol\company.com\scripts`) because every domain user can read that share.

**Precedence fix.** At first the minimum length stayed at 7. The built-in *Default Domain Policy* had link order 1 and was winning. After I moved my GPO to link order 1:

```powershell
gpupdate /force
Get-ADDefaultDomainPasswordPolicy                              # MinPasswordLength : 10
Get-GPInheritance -Target "OU=_Users,DC=company,DC=com"
```
**Before:**

![Before](../screenshots/19-troubleshoot-gpo-precedence-before.png)

**After:**

![After](../screenshots/20-gpo-precedence-fixed.png)

---

## 8. Windows 11 client and domain join

1. Created CLIENT-01 with EFI, TPM 2.0, and unattended install off.
2. During setup: **Set up for work or school → Sign-in options → Domain join instead**, which creates a local account. This screen wants a cloud Entra ID account, and my domain is on-premises.
3. Activated on NAT (`slmgr /dlv` → Licensed), then moved the client to `labnet`.
4. Requested an address from **my** DHCP server:
   ```powershell
   ipconfig /release
   ipconfig /renew
   ipconfig /all
   ```
   ![Client DHCP lease](../screenshots/24-client-dhcp-lease.png)
5. Checked that the client could find the domain controller:
   ```powershell
   ping SRV-DC01
   nslookup company.com
   ```
   ![Ping and nslookup](../screenshots/25-client-ping-nslookup.png)
6. `sysdm.cpl` → renamed the PC to **CLIENT-01** and joined **company.com** using domain admin credentials:

   ![Domain join](../screenshots/26-client-domain-join-welcome.png)
7. Confirmed from the server:
   ```powershell
   Get-ADComputer CLIENT-01
   Get-DhcpServerv4Lease -ScopeId 192.168.1.0
   ```
   ![Server confirmation](../screenshots/27-server-adcomputer-dhcp-lease.png)

---

## 9. Testing as employees

**John (IT-Users)** logged in as `COMPANY\john`:
- `gpresult /r` showed **User Restrictions** applied, and John is a member of **IT-Users**:

  ![gpresult](../screenshots/29-gpresult-john.png)
- The wallpaper applied and Control Panel was blocked:

  ![GPO applied](../screenshots/32-gpo-wallpaper-and-control-panel-blocked.png)
- He created a file in `\\SRV-DC01\CompanyData\IT` (**Modify** access):

  ![John creates file](../screenshots/33-john-creates-file-it-share.png)

**Mary (HR-Users)** logged in as `COMPANY\mary`:
- She could open John's file (**Read** access) but was **denied** when creating a file:

  ![Mary denied](../screenshots/34-mary-access-denied.png)

---

## 10. Monitoring and backup

**Health check:**
```powershell
Get-Service NTDS, DNS, DHCPServer | Select-Object Name, Status
dcdiag /q
```
Every `dcdiag` test passed except **DFSREvent**, which flags warning events from SYSVOL's first setup on a brand-new DC within the last 24 hours. SYSVOL was working: clients received GPOs and NETLOGON files.

![dcdiag](../screenshots/35-dcdiag-dfsrevent.png)

**Event logs:**
```powershell
Get-WinEvent -FilterHashtable @{LogName='System'; Level=1,2} -MaxEvents 10 |
    Format-Table TimeCreated, Id, ProviderName -AutoSize
```
Event **7043** (a service didn't stop during shutdown) explained why the server kept hanging on shutdown.

![System log](../screenshots/36-system-log-errors.png)

In the Security log, event **4768** (*a Kerberos authentication ticket was requested*) is recorded on the DC for every domain login. This is the same data a SIEM watches for password-guessing attacks.

![Event 4768](../screenshots/37-security-4768-kerberos.png)

**System State backup** to a dedicated 20 GB virtual disk:
```powershell
Initialize-Disk -Number 1 -PartitionStyle GPT
New-Partition -DiskNumber 1 -DriveLetter E -UseMaximumSize
Format-Volume -DriveLetter E -FileSystem NTFS -NewFileSystemLabel Backup
Install-WindowsFeature Windows-Server-Backup
wbadmin start systemstatebackup -backupTarget:E: -quiet
wbadmin get versions
```
![Backup disk](../screenshots/39-backup-disk-setup.png)

![Backup success](../screenshots/40-backup-success.png)

![wbadmin versions](../screenshots/41-wbadmin-get-versions.png)
