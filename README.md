# Windows Server Active Directory Lab

**I built a small company's IT setup from scratch and then tested it as two employees.**

One server controls who can log in, gives every computer its network address, stores the company's shared files, and enforces security rules on employee PCs. To prove it worked, I logged into a Windows 11 laptop as two fake employees: **John from IT** and **Mary from HR**. I checked that each could do exactly what their job allowed, and that Mary was **blocked** from changing files she should only be able to read.

Built in VirtualBox on a MacBook using free Microsoft evaluation software. Along the way I hit **25 real problems** and documented how I solved each one.

| | |
|---|---|
| 📘 **Full step-by-step build** | [docs/build-guide.md](docs/build-guide.md) |
| 🛠️ **All 25 problems and fixes** | [docs/troubleshooting.md](docs/troubleshooting.md) |
| ⚙️ **Health-check script** | [scripts/verify-lab.ps1](scripts/verify-lab.ps1) |

---

## How it works

```mermaid
flowchart LR
    subgraph LAB["Private lab network (no internet)"]
        PC["💻 CLIENT-01<br/>Windows 11 laptop<br/>Employees: John (IT), Mary (HR)"]
        DC["🖥️ SRV-DC01<br/>Windows Server 2022<br/>The company's main server"]
    end
    PC -- "1. Can I have a network address?" --> DC
    PC -- "2. Where is company.com?" --> DC
    PC -- "3. Here's my username and password" --> DC
    PC -- "4. Open the shared company folder" --> DC
```

| The server's job | In everyday terms | Technical name |
|---|---|---|
| Keeps the list of employees, passwords, and departments | The company's ID badge office | Active Directory |
| Hands each computer an address when it connects | A receptionist assigning desk numbers | DHCP |
| Translates names like `company.com` into addresses | The company phone directory | DNS |
| Stores shared folders with different access per department | A filing room with locked cabinets | File share + NTFS permissions |
| Pushes rules to every employee's PC automatically | A company policy handbook that enforces itself | Group Policy |
| Saves a copy of everything in case the server fails | An off-site backup of the badge office's records | Windows Server Backup |

---

## What I proved

I tested everything from the employee's laptop, not just on the server:

| Test | Who | Expected | Result |
|---|---|---|---|
| Laptop got a network address from **my** server | CLIENT-01 | `192.168.1.50` from `192.168.1.10` | ✅ |
| Laptop joined the company domain | CLIENT-01 | "Welcome to the company.com domain" | ✅ |
| Company wallpaper applied automatically | John | Image set by Group Policy | ✅ |
| Control Panel blocked for employees | John | "Restrictions in effect" | ✅ |
| Create a file in the IT folder | John (IT, can edit) | Allowed | ✅ |
| Open John's file | Mary (HR, read-only) | Allowed | ✅ |
| Create a file | Mary (HR, read-only) | **Blocked** | ✅ Blocked |

**Mary gets blocked.** This is the most important result. It proves *least privilege*: people get only the access their job needs, and the server actually enforces it.

![Mary is denied permission to create a file](screenshots/34-mary-access-denied.png)

**John (IT) can create files in the shared IT folder:**

![John creates a file in the IT share](screenshots/33-john-creates-file-it-share.png)

**Group Policy applied:** the company wallpaper is set, and Control Panel is blocked for employees:

![Wallpaper applied and Control Panel blocked](screenshots/32-gpo-wallpaper-and-control-panel-blocked.png)

**The laptop got its address from my server and joined the domain:**

![Client received IP from the lab DHCP server](screenshots/24-client-dhcp-lease.png)

![Welcome to the company.com domain](screenshots/26-client-domain-join-welcome.png)

---

## Skills demonstrated

| Area | What I did |
|---|---|
| **Windows Server 2022** | Installed and configured the server; static IP; added roles with Server Manager **and** PowerShell |
| **Active Directory** | Created the `company.com` domain, organizational units, users, and security groups |
| **DNS** | Verified forward zones; built the reverse lookup zone the guide said already existed |
| **DHCP** | Authorized the server in AD, created an address pool, and set the router/DNS/domain options |
| **File sharing and permissions** | Two-layer permissions (share + NTFS) with IT = edit, HR = read-only, everyone else removed |
| **Group Policy** | Password rules for the whole domain; wallpaper and Control Panel block for employees only; fixed a policy-precedence conflict |
| **Endpoint management** | Built a Windows 11 client, joined it to the domain, tested logins and policies |
| **Monitoring** | `dcdiag` health checks; Event Viewer, including Security event **4768** (login tickets), which SIEM tools watch |
| **Backup** | Added a dedicated backup disk; System State backup with `wbadmin` |
| **Troubleshooting** | 25 issues diagnosed one layer at a time ([full log](docs/troubleshooting.md)) |

---

## Troubleshooting highlights

**1. A black screen instead of the company wallpaper.** I checked one layer at a time:
- `gpresult /r`: did the policy reach John? **Yes**, so the policy wasn't the problem.
- `Test-Path`: can the laptop find the image? **No.**
- `Get-ChildItem`: what's actually in the folder? The file was really named **`wallpaper.jpg.jpg`**. Windows hides file extensions, so it *looked* correct.
- I renamed it and the wallpaper appeared.

![Finding the hidden double extension](screenshots/30-troubleshoot-wallpaper-jpg-jpg-fixed.png)

**2. The password rule wasn't taking effect.** I set a 10-character minimum, but the server still enforced 7. `Get-GPInheritance` showed Microsoft's built-in policy was ranked *above* mine, so it won. I moved mine to the top and the 10-character rule took effect.

**3. "The server is not operational" while creating the domain.** The setup wizard defaults to *joining an existing* domain, which didn't exist yet. Choosing **Add a new forest** created it.

➡️ [All 25 problems, with causes and fixes](docs/troubleshooting.md)

---

## Where I changed the original guide

I started from the *Windows Server Administration – End to End Lab* (L2 Series by Wasim (IT)) and fixed it where it was wrong or incomplete:

| The guide said | What I did instead | Why |
|---|---|---|
| The reverse DNS zone is created automatically | Created it myself | It isn't created automatically |
| Install DHCP and create a scope | Also **authorized** DHCP in Active Directory | Windows won't let it hand out addresses until it's authorized, which protects against rogue servers |
| Link one policy, including "block Control Panel," to the whole domain | Split it into two policies; the Control Panel block applies to employees only | The original would have locked the administrator out too |
| Store files on drive `D:` | Used `C:` | D: was the CD drive in this setup |
| Back up to the server | Added a separate backup disk first | Backups on the same disk are useless if that disk fails |

---

## What I learned

> *Draft. Edit this into your own words.*

- **Check one layer at a time instead of guessing.** Almost every fix came from asking "does this step work?" before moving to the next one. The black wallpaper looked like a Group Policy problem, but the policy was fine; the file name was wrong.
- **Configuring something isn't the same as proving it works.** The server said permissions were set, but I only *knew* least privilege worked when Mary got "Access Denied."
- **Read the error message.** Most of my PowerShell errors named the exact word that was wrong, such as a missing hyphen, a zero instead of the letter O, or a missing comma.
- **Don't trust a guide blindly.** The guide I followed had mistakes, and spotting them meant understanding *why* each step exists.
- **Take snapshots before big changes.** Being able to roll back made it safe to experiment.

---

## Lab setup

| Computer | Operating system | Role | Address |
|---|---|---|---|
| **SRV-DC01** | Windows Server 2022 | Domain controller, DNS, DHCP, file server | `192.168.1.10` (fixed) |
| **CLIENT-01** | Windows 11 Enterprise | Employee laptop | `192.168.1.50` (from DHCP) |

- **Host:** 2020 Intel MacBook Pro, 16 GB RAM, Oracle VirtualBox
- **Network:** VirtualBox *Internal Network*, fully isolated from my home network and the internet
- **Domain:** `company.com`

<details>
<summary><b>📖 Key terms, explained simply</b> (click to expand)</summary>

| Term | Plain-English meaning |
|---|---|
| **Domain** | A group of computers and users managed together by one central server. Here it's `company.com`. |
| **Domain controller (DC)** | The central server that runs the domain and checks every login. |
| **Active Directory (AD)** | Microsoft's database of users, computers, and groups in the domain. |
| **OU (Organizational Unit)** | A folder inside Active Directory for organizing users and computers, so rules can target specific groups of people. |
| **Security group** | A set of users who share permissions, like `IT-Users`. You give access to the group, not to each person. |
| **DHCP** | Automatically gives each computer an IP address and network settings. |
| **DNS** | Turns names like `company.com` into IP addresses, like a phone book. |
| **Share permissions** | Who can reach a folder over the network. |
| **NTFS permissions** | What a person can do with files once they reach them (read, edit, full control). The stricter of the two layers wins. |
| **Least privilege** | Giving people only the access they need for their job, and nothing more. |
| **Group Policy / GPO** | Rules set once on the server that every computer and user follows automatically. |
| **Kerberos / Event 4768** | Kerberos is how domain logins are verified. Event 4768 is the log entry the server writes each time someone logs in. |
| **System State backup** | A backup of the domain's critical data: users, passwords, policies, and settings. |
| **Snapshot** | A save point for a virtual machine that I can roll back to if something breaks. |

</details>

---

## Repository contents

```
├── README.md                ← you are here (overview)
├── docs/
│   ├── build-guide.md       ← every step of the build, with screenshots
│   └── troubleshooting.md   ← all 25 problems: symptom, cause, fix
├── scripts/
│   └── verify-lab.ps1       ← read-only health check of the server
└── screenshots/             ← 41 screenshots, numbered in build order
```

## What I'd add next

- A second domain controller, to see how two servers keep Active Directory in sync
- Folder-level permissions so IT and HR each manage only their own folder
- Account lockout after repeated wrong passwords, with login events sent to a SIEM, building on my [Suricata IDS lab](https://github.com/oma576/suricata-ids-homelab)
- Automating the whole build with one PowerShell script

---

*Lab environment only: evaluation software on an isolated virtual network. No real passwords appear in this repository.*
