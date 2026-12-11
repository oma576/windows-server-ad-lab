# Troubleshooting Log

Every problem I hit while building this lab, in the order it happened. Each entry gives the **symptom**, the **cause**, and the **fix**. Screenshots are linked where I captured them.

---

## Setup and installation

### 1. Evaluation copies must activate online
- **Symptom:** The lab network is meant to be isolated with no internet, but Windows Server evaluation copies must activate online within 10 days or they start shutting down automatically.
- **Fix:** Installed each VM on VirtualBox **NAT** first, confirmed activation with `slmgr /dlv` (**License Status: Licensed**), and only then moved it to the isolated `labnet` network.
- 📷 [04-activation-licensed.png](../screenshots/04-activation-licensed.png)

### 2. VirtualBox installs Windows on its own
- **Symptom:** VirtualBox's new-VM wizard defaults to an unattended install, which picks the edition and skips the setup screens.
- **Fix:** Unchecked **Proceed with Unattended Installation** so I could choose *Standard (Desktop Experience)* and set up the install myself.

### 3. Can't send Ctrl+Alt+Del to the login screen on a Mac
- **Cause:** On macOS, VirtualBox's Host key is **Left ⌘**, so keyboard shortcuts don't work the way they would on a PC.
- **Fix:** Used **Input → Keyboard → Insert Ctrl-Alt-Del** from the menu bar. Also learned that **Host + R resets the VM**, so ⌘+R can't be used as Win+R.

### 4. Windows Update stuck at "Installing – 100%"
- **Cause:** Cumulative updates keep working in the background after the progress bar fills, which is slow in a VM.
- **Fix:** Waited, then restarted. The update finished during the reboot.
- 📷 [03-windows-update.png](../screenshots/03-windows-update.png)

### 5. Server still had a 10.0.2.x address
- **Symptom:** `ipconfig /all` showed `10.0.2.15`, **DHCP Enabled: Yes**, and internet DNS servers.
- **Cause:** The adapter was still on VirtualBox NAT, which runs its own DHCP.
- **Fix:** Switched Adapter 1 to **Internal Network `labnet`**, then set the static IP `192.168.1.10/24`, gateway `192.168.1.1`, and DNS `127.0.0.1`.
- 📷 [07-static-ip-ipconfig.png](../screenshots/07-static-ip-ipconfig.png)

---

## Active Directory and DNS

### 6. "Encountered an error contacting domain company.com. The server is not operational."
- **Cause:** The promotion wizard defaults to **Add a domain controller to an existing domain**. No `company.com` existed yet, so there was nothing to contact.
- **Fix:** Selected **Add a new forest** and entered `company.com` as the root domain name.
- 📷 [08-troubleshoot-existing-domain-error.png](../screenshots/08-troubleshoot-existing-domain-error.png)

### 7. `Select-Object` ParameterBindingException
- **Cause:** A missing comma: `Select-Object DNSRoot, NetBIOSName PDCEmulator`.
- **Fix:** `Select-Object DNSRoot, NetBIOSName, PDCEmulator`.
- 📷 [09-get-addomain-success.png](../screenshots/09-get-addomain-success.png)

### 8. The guide says the reverse lookup zone already exists
- **Cause:** AD DS creates the forward zones automatically, but **not** the reverse zone.
- **Fix:** Created a new **Primary, AD-integrated** reverse zone for `192.168.1` (`1.168.192.in-addr.arpa`) and enabled **Update associated pointer (PTR) record** on the server's A record.

### 9. `nslookup` shows "DNS request timed out" and "Server: UnKnown," but still answers
- **Cause:** Before answering, `nslookup` looks up the name of the DNS server it's using. Promotion set the IPv6 DNS server to `::1`, and there is no IPv6 reverse zone, so that first lookup times out.
- **Result:** Harmless. `nslookup company.com 192.168.1.10` queries over IPv4, the new reverse zone names the server, and the output is clean (**Server: SRV-DC01.company.com**).
- 📷 [10-dns-nslookup.png](../screenshots/10-dns-nslookup.png) → [11-nslookup-clean-ipv4.png](../screenshots/11-nslookup-clean-ipv4.png)

### 10. `Get_ADGroupMember` not recognized
- **Cause:** I typed an underscore. PowerShell cmdlets always use a **Verb-Noun** pattern joined by a hyphen.
- **Fix:** `Get-ADGroupMember`.
- 📷 [12-groups-and-membership.png](../screenshots/12-groups-and-membership.png)

---

## DHCP

### 11. No "Complete DHCP configuration" flag in Server Manager
- **Cause:** The DHCP role had never been installed. `Get-WindowsFeature DHCP` showed `[ ] DHCP Server … Available` (Server Manager showed **Roles: 3**).
- **Fix:** `Install-WindowsFeature DHCP -IncludeManagementTools`, then authorized the server in AD.
- 📷 [14-dhcp-feature-not-installed.png](../screenshots/14-dhcp-feature-not-installed.png)

### 12. `Get-DhcpServerv40ptionValue` not recognized
- **Cause:** I typed a **zero (0)** instead of the letter **O** in "Option." The two look almost identical in the console font.
- **Fix:** Used **Tab completion** (`Get-DhcpServerv4Op` + Tab). If Tab doesn't complete a command, it's misspelled.
- 📷 [15-dhcp-authorized-scope-active.png](../screenshots/15-dhcp-authorized-scope-active.png)

---

## File share and permissions

### 13. The guide uses `D:\Shares\CompanyData`
- **Cause:** D: is the VM's CD drive.
- **Fix:** Used `C:\Shares\CompanyData` instead.

### 14. "Name Not Found" when adding share permissions
- **Cause:** A typo, `Authenicated Users`.
- **Fix:** `Authenticated Users`. It's faster and safer to type part of a name and click **Check Names**.
- 📷 [17-troubleshoot-name-not-found.png](../screenshots/17-troubleshoot-name-not-found.png)

---

## Group Policy

### 15. Design issue: the guide links Control Panel restrictions to the whole domain
- **Problem:** A domain-level link would also block **Administrator** from Control Panel.
- **Fix:** Split the settings into two GPOs: **Domain Password Policy** linked to the domain, and **User Restrictions** (wallpaper and Control Panel) linked to the `_Users` OU.

### 16. Password policy not applying (minimum length still 7)
- **Symptom:** `Get-ADDefaultDomainPasswordPolicy` showed `MinPasswordLength : 7` after setting 10.
- **Cause:** `Get-GPInheritance` listed `{…, Default Domain Policy, Domain Password Policy}`. The built-in policy had **link order 1**, so it won.
- **Fix:** Moved Domain Password Policy to link order 1, then ran `gpupdate /force` → `MinPasswordLength : 10`.
- 📷 [19-troubleshoot-gpo-precedence-before.png](../screenshots/19-troubleshoot-gpo-precedence-before.png) → [20-gpo-precedence-fixed.png](../screenshots/20-gpo-precedence-fixed.png)

### 17. `Get-GPInheritance -Target "OU_Users,DC=company.DC=com"` failed
- **Cause:** Invalid LDAP **distinguished name** syntax: a missing `=` and a period where a comma belongs.
- **Fix:** `"OU=_Users,DC=company,DC=com"`. Read it right to left: `com` → `company` → `_Users`.

---

## Windows 11 client

### 18. "The virtual machine failed to boot… DVD: <not selected>"
- **Cause:** The "Press any key to boot from CD" prompt timed out, so the VM tried to boot from the empty disk.
- **Fix:** Confirmed the Windows 11 ISO (`…CLIENTENTERPRISEEVAL…`) was attached, put **Optical above Hard Disk** in the boot order, and tapped a key as soon as the VM started.
- 📷 [21-troubleshoot-client-no-boot-iso.png](../screenshots/21-troubleshoot-client-no-boot-iso.png)

### 19. Setup asks for a work or school (Entra ID) account
- **Cause:** That screen expects a cloud Microsoft Entra ID account, and my domain is on-premises AD.
- **Fix:** Chose **Sign-in options → Domain join instead** to create a local account, then joined the domain later.
- 📷 [22-client-oobe-work-or-school.png](../screenshots/22-client-oobe-work-or-school.png)

### 20. "ms-settings:display" has no associated app, and there's no taskbar after first login
- **Cause:** Windows was still setting up built-in apps for the new profile.
- **Fix:** Waited a few minutes. **Ctrl+Esc** opens Start without the Windows key.

### 21. `Get-DHhcpServerv4Lease` not recognized
- **Cause:** A typo (an extra "h").
- **Fix:** `Get-DhcpServerv4Lease -ScopeId 192.168.1.0`.

### 22. John's desktop was black instead of showing the GPO wallpaper
I worked through it one layer at a time:
1. `gpresult /r` → **User Restrictions** *was* applied, so the policy itself was fine.
2. `Test-Path \\company.com\NETLOGON\wallpaper.jpg` → **False**: the client couldn't find the file.
3. `Get-ChildItem \\company.com\NETLOGON` → the real name was **`wallpaper.jpg.jpg`**. Explorer hides known extensions, so it *displayed* as `wallpaper.jpg`.
4. Renamed it on the server → `Test-Path` returned **True** → `gpupdate /force`, signed out and back in → the wallpaper applied.
- **Lesson:** Turn on **View → Show → File name extensions** on every machine.
- 📷 [28-troubleshoot-black-wallpaper.png](../screenshots/28-troubleshoot-black-wallpaper.png) → [29-gpresult-john.png](../screenshots/29-gpresult-john.png) → [30-troubleshoot-wallpaper-jpg-jpg-fixed.png](../screenshots/30-troubleshoot-wallpaper-jpg-jpg-fixed.png) → [32-gpo-wallpaper-and-control-panel-blocked.png](../screenshots/32-gpo-wallpaper-and-control-panel-blocked.png)

---

## Monitoring and backup

### 23. `dcdiag /q` → "failed test DFSREvent"
- **Cause:** The test flags *any* DFSR warning or error event in the last 24 hours. On a brand-new DC, those come from SYSVOL's first setup and from unclean shutdowns.
- **Assessment:** Not an active failure. SYSVOL was working (clients received GPOs and NETLOGON files), and every other test passed. I'll re-run it after 24 hours.
- 📷 [35-dcdiag-dfsrevent.png](../screenshots/35-dcdiag-dfsrevent.png)

### 24. Server hangs on shutdown
- **Evidence:** The System log showed **Event 7043** (a service did not shut down properly), plus a hidden **Shutdown Event Tracker** dialog waiting for a reason.
- **Fix:** Answered the Shutdown Event Tracker, or used `shutdown /s /t 0 /f`, with **Machine → ACPI Shutdown** as a fallback. I took a snapshot before any forced power-off.
- 📷 [36-system-log-errors.png](../screenshots/36-system-log-errors.png)

### 25. `wbadmin` → "The specified backup location could not be found"
- **Cause:** The new 20 GB disk was attached and online, but still **RAW** with no E: drive, because the one-line setup pipeline had failed. A separate typo (`-PartitonStyle`) also showed up when I re-ran it, and I'd first put two commands on one line.
- **Fix:** Ran the steps one at a time: `Initialize-Disk -Number 1 -PartitionStyle GPT` → `New-Partition -DiskNumber 1 -DriveLetter E -UseMaximumSize` → `Format-Volume -DriveLetter E -FileSystem NTFS -NewFileSystemLabel Backup`. The backup then completed.
- **Side note:** The new partition was #2 at offset 16 MB because GPT disks get a hidden 16 MB **Microsoft Reserved Partition** first.
- 📷 [38-troubleshoot-disk-raw-no-e.png](../screenshots/38-troubleshoot-disk-raw-no-e.png) → [39-backup-disk-setup.png](../screenshots/39-backup-disk-setup.png) → [40-backup-success.png](../screenshots/40-backup-success.png)
